from http.client import HTTPException

import edge_tts
from google.genai import types, errors
from pydantic import ValidationError

from app.services.catalog_service import (
    MODEL_NAME,
    get_gemini_client,
    CatalogGenerationError,
)
from app.schemas.voice import (
    VoiceUnderstandRequest,
    VoiceCommandResult,
)

import logging

logger = logging.getLogger(__name__)

SYSTEM_INSTRUCTIONS = """
You are the intelligent voice assistant for an artisan marketing companion app.
Understand natural speech in English, Hindi, and Hinglish, including regional phrasing,
code-switching, and minor speech-to-text errors.

SUPPORTED INTENTS:
1. add_product: Open the blank Add Product form.
2. generate_catalog: User speaks a product description to generate a catalog draft
   (e.g., "Make a listing for my handmade blue pottery vase made in Jaipur, clay cost 200 rupees").
   Put the spoken description into `catalog_text`.
3. list_products: View active drafts and published products.
4. find_product: Locate/highlight a specific product.
5. edit_product: Edit fields of an existing product OR the currently open draft in the editor
   (title, description, category, price, or investment costs: materials_cost_inr, labor_hours,
   labor_rate_inr_per_hr, packaging_cost_inr, overhead_cost_inr).
6. suggest_price: Calculate or update the ML price suggestion for the open draft or a named product.
7. enhance_image: Run AI image enhancement on the open draft's uploaded photo.
8. share_product: Share a published product link.
9. publish_product: Publish a draft product.
10. archive_product: Archive or unpublish a published product.
11. republish_product: Republish an archived product.
12. save_draft: Save the current draft/edits in the editor.
13. load_archived_products: View archived products.
14. open_profile: Open the artisan's profile/language settings screen.
15. go_home: Go back to the main product catalog home screen.
16. unknown: Cannot be mapped to any app capability.

RULES:
- Understand intent semantically; never rely on exact keyword templates.
- Match `response_language` ("hi", "en", or "hinglish") to the user's utterance.
- Always provide a short, natural `assistant_reply` in that same language.
- If `is_editor_open` is true and the user says "change the price to 500" or "add 3 hours labor"
  without naming a product, set intent to `edit_product` with `product_query: null` and populate `updates`.
- If `is_editor_open` is false and a product-specific command lacks a product name and no
  `context_product_title` applies, set `needs_clarification: true` and provide a short `clarification_question`.
- Never invent prices, titles, or costs.
"""


class VoiceUnderstandingError(Exception):
    def __init__(
        self,
        message: str,
        provider_status_code: int | None = None,
    ):
        super().__init__(message)
        self.provider_status_code = provider_status_code


def understand_voice_command(
    request: VoiceUnderstandRequest,
) -> VoiceCommandResult:
    try:
        client = get_gemini_client()

        response = client.models.generate_content(
            model=MODEL_NAME,
            contents=f"""
                Language hint: {request.language_hint}
                Editor screen currently open: {request.is_editor_open}

                Previous product context:
                <context_product>
                {request.context_product_title or "No product context available"}
                </context_product>

                User command:
                <voice_command>
                {request.transcript}
                </voice_command>
                """,
            config=types.GenerateContentConfig(
                system_instruction=SYSTEM_INSTRUCTIONS,
                response_mime_type="application/json",
                response_schema=VoiceCommandResult,
                temperature=0.1,
            ),
        )

        if not response.text:
            raise VoiceUnderstandingError("Gemini returned an empty response.")

        return VoiceCommandResult.model_validate_json(response.text)

    except VoiceUnderstandingError as exc:
        logger.exception(
            "Voice understanding failed. Provider status: %s",
            exc.provider_status_code,
        )

        if str(exc) == "Gemini API key is not configured.":
            raise HTTPException(
                status_code=503,
                detail="Voice understanding is not configured.",
            ) from exc

        if exc.provider_status_code == 503:
            raise HTTPException(
                status_code=503,
                detail="AI service is temporarily unavailable.",
            ) from exc

        if exc.provider_status_code == 429:
            raise HTTPException(
                status_code=429,
                detail="AI service rate limit reached.",
            ) from exc

        raise HTTPException(
            status_code=502,
            detail="Unable to understand the voice command.",
        ) from exc


async def synthesize_speech_mp3(text: str, language: str = "en-IN") -> bytes:
    """Generate natural neural TTS audio (MP3 bytes) for Indian English or Hindi."""
    voice = "hi-IN-SwaraNeural" if language == "hi-IN" else "en-IN-NeerjaNeural"
    communicate = edge_tts.Communicate(text=text.strip(), voice=voice, rate="-5%")
    audio_chunks: list[bytes] = []

    async for chunk in communicate.stream():
        if chunk["type"] == "audio":
            audio_chunks.append(chunk["data"])

    if not audio_chunks:
        raise VoiceUnderstandingError("TTS synthesis returned empty audio.")

    return b"".join(audio_chunks)