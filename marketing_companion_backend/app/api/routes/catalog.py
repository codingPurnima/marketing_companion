from fastapi import APIRouter, HTTPException, status, Depends
from typing import Annotated

from app.dependencies.auth import(
    AuthenticatedUser,
    get_current_user
)

from app.schemas.catalog import (
    CatalogDraft,
    CatalogGenerateRequest,
)
from app.services.catalog_service import (
    CatalogGenerationError,
    generate_catalog,
)

from app.dependencies.auth import (
    AuthenticatedContext,
    get_current_user,
)

from app.services.product_service import (
    ProductServiceError,
    ProductNotFoundError,
    ProductStatusError,
    list_archived_products,
    list_product_drafts,
    save_product_draft,
    update_product_publication,
    update_product,
    delete_product_image,
)

from app.schemas.catalog import (
    CatalogDraft,
    CatalogGenerateRequest,
    PriceSuggestion,
    PriceSuggestionRequest,
)
from app.services.pricing_service import suggest_product_price

router = APIRouter(prefix="/catalog", tags=["catalog"])


@router.post("/generate", response_model=CatalogDraft)
async def generate_catalog_draft(
    request: CatalogGenerateRequest,
    context: Annotated[
        AuthenticatedContext, Depends(get_current_user)
    ]
) -> CatalogDraft:
    try:
        draft = generate_catalog(request.product_text)
        if request.investments is not None:
            draft.investments = request.investments

        draft.price_suggestion = await suggest_product_price(
            context,
            title=draft.title,
            description=draft.description,
            category=draft.category,
            materials=draft.materials,
            investments=draft.investments,
        )
        return draft
    except CatalogGenerationError as exc:
        if str(exc) == "Gemini API key is not configured.":
            raise HTTPException(
                status_code=503,
                detail="Catalogue generation is not configured yet.",
            ) from exc

        if exc.provider_status_code == 503:
            raise HTTPException(
                status_code=503,
                detail=(
                    "The AI service is temporarily overloaded. "
                    "Please wait a little and try again."
                ),
            ) from exc

        if exc.provider_status_code == 429:
            raise HTTPException(
                status_code=429,
                detail=(
                    "The AI service is rate-limited. "
                    "Please wait before trying again."
                ),
            ) from exc

        raise HTTPException(
            status_code=502,
            detail="Unable to generate the catalog right now.",
        ) from exc

@router.post("/drafts", status_code=201)
async def create_catalog_draft(
    draft: CatalogDraft,
    context: Annotated[
        AuthenticatedContext,
        Depends(get_current_user),
        ],
    ):
        try:
            return await save_product_draft(context, draft)

        except ProductServiceError as exc:
            print(str(exc))
            raise HTTPException(
                status_code=502,
                detail="Unable to save the product draft.",
            ) from exc


@router.get("/drafts")
async def get_catalog_drafts(
    context: Annotated[
            AuthenticatedContext,
            Depends(get_current_user),
        ],
    ):
    try:
        return await list_product_drafts(context)

    except ProductServiceError as exc:
        raise HTTPException(
            status_code=502,
            detail="Unable to retrieve product drafts.",
        ) from exc

@router.get("/archived")
async def get_archived_products(
    context: Annotated[
        AuthenticatedContext,
        Depends(get_current_user),
    ],
):
    try:
        return await list_archived_products(context)

    except ProductServiceError as exc:
        raise HTTPException(
            status_code=502,
            detail="Unable to retrieve archived products.",
        ) from exc

@router.patch("/{product_id}")
async def edit_catalog_product(
    product_id: str,
    draft: CatalogDraft,
    context: Annotated[
        AuthenticatedContext,
        Depends(get_current_user),
    ],
):
    try:
        return await update_product(
            context,
            product_id,
            draft,
        )

    except ProductNotFoundError as exc:
        raise HTTPException(
            status_code=404,
            detail="Product not found.",
        ) from exc

    except ProductServiceError as exc:
        raise HTTPException(
            status_code=502,
            detail="Unable to update the product.",
        ) from exc

    
@router.patch("/{product_id}/publish")
async def publish_product(
    product_id: str,
    context: Annotated[
        AuthenticatedContext,
        Depends(get_current_user),
    ],
):
    try:
        return await update_product_publication(
            context,
            product_id,
            publish=True,
        )

    except ProductNotFoundError as exc:
        raise HTTPException(
            status_code=404,
            detail="Product not found.",
        ) from exc

    except ProductStatusError as exc:
        raise HTTPException(
            status_code=409,
            detail=str(exc),
        ) from exc

    except ProductServiceError as exc:
        raise HTTPException(
            status_code=502,
            detail="Unable to publish the product.",
        ) from exc


@router.patch("/{product_id}/unpublish")
async def unpublish_product(
    product_id: str,
    context: Annotated[
        AuthenticatedContext,
        Depends(get_current_user),
    ],
):
    try:
        return await update_product_publication(
            context,
            product_id,
            publish=False,
        )

    except ProductNotFoundError as exc:
        raise HTTPException(
            status_code=404,
            detail="Product not found.",
        ) from exc

    except ProductStatusError as exc:
        raise HTTPException(
            status_code=409,
            detail=str(exc),
        ) from exc

    except ProductServiceError as exc:
        raise HTTPException(
            status_code=502,
            detail="Unable to unpublish the product.",
        ) from exc


@router.post("/suggest-price", response_model=PriceSuggestion)
async def get_price_suggestion(
    request: PriceSuggestionRequest,
    context: Annotated[
        AuthenticatedContext, Depends(get_current_user)
    ],
) -> PriceSuggestion:
    return await suggest_product_price(
        context,
        title=request.title,
        description=request.description,
        category=request.category,
        materials=request.materials,
        investments=request.investments,
    )


@router.delete("/{product_id}/image")
async def remove_product_image(
    product_id: str,
    context: Annotated[
        AuthenticatedContext,
        Depends(get_current_user),
    ],
):
    try:
        return await delete_product_image(context, product_id)
    except ProductNotFoundError as exc:
        raise HTTPException(
            status_code=404,
            detail="Product not found.",
        ) from exc
    except ProductServiceError as exc:
        raise HTTPException(
            status_code=502,
            detail="Unable to delete the product image.",
        ) from exc