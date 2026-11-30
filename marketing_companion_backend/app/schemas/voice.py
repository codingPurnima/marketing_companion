from typing import Literal

from pydantic import BaseModel, Field


VoiceIntent = Literal[
    "add_product",
    "generate_catalog",
    "list_products",
    "find_product",
    "edit_product",
    "suggest_price",
    "enhance_image",
    "share_product",
    "publish_product",
    "archive_product",
    "republish_product",
    "save_draft",
    "load_archived_products",
    "open_profile",
    "go_home",
    "unknown",
]


class ProductUpdates(BaseModel):
    title: str | None = None
    description: str | None = None
    category: Literal[
        "pottery",
        "textiles",
        "weaving",
        "woodwork",
        "metalwork",
        "jewelry",
        "paintings",
        "other",
    ] | None = None
    price: float | None = Field(default=None, ge=0)
    materials_cost_inr: float | None = Field(default=None, ge=0)
    labor_hours: float | None = Field(default=None, ge=0)
    labor_rate_inr_per_hr: float | None = Field(default=None, ge=0)
    packaging_cost_inr: float | None = Field(default=None, ge=0)
    overhead_cost_inr: float | None = Field(default=None, ge=0)


class VoiceUnderstandRequest(BaseModel):
    transcript: str = Field(min_length=1, max_length=1000)
    language_hint: Literal["auto", "hi-IN", "en-IN"] = "auto"
    context_product_title: str | None = Field(
        default=None,
        max_length=200,
    )
    is_editor_open: bool = False


class VoiceCommandResult(BaseModel):
    intent: VoiceIntent
    product_query: str | None = None
    catalog_text: str | None = None
    updates: ProductUpdates | None = None
    assistant_reply: str | None = Field(
        default=None,
        description="Short, warm spoken acknowledgment/question in the user's language.",
    )
    confidence: float = Field(ge=0, le=1)
    response_language: Literal[
        "hi",
        "en",
        "hinglish",
        "unknown",
    ]
    needs_clarification: bool = False
    clarification_question: str | None = None


class TtsRequest(BaseModel):
    text: str = Field(min_length=1, max_length=1500)
    language: Literal["en-IN", "hi-IN"] = "en-IN"