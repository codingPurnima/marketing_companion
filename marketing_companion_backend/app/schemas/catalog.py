from typing import Literal

from pydantic import BaseModel, Field


ProductCategory = Literal[
    "pottery",
    "textiles",
    "weaving",
    "woodwork",
    "metalwork",
    "jewelry",
    "paintings",
    "other",
]


class InvestmentBreakdown(BaseModel):
    """Artisan cost and effort inputs for a product."""

    materials_cost_inr: float = Field(
        default=0.0,
        ge=0,
        description="Cost of raw materials in INR (clay, yarn, dye, wood, metal, etc.).",
    )
    labor_hours: float = Field(
        default=0.0,
        ge=0,
        description="Estimated hours spent making the product.",
    )
    labor_rate_inr_per_hr: float | None = Field(
        default=None,
        ge=0,
        description="Hourly labor value in INR if mentioned or known; otherwise null.",
    )
    packaging_cost_inr: float = Field(
        default=0.0,
        ge=0,
        description="Packaging cost in INR if mentioned; otherwise 0.",
    )
    overhead_cost_inr: float = Field(
        default=0.0,
        ge=0,
        description="Transport, fuel, or other overhead in INR if mentioned; otherwise 0.",
    )
    desired_margin_pct: float = Field(
        default=25.0,
        ge=0,
        le=300,
        description="Target profit margin percentage above total cost.",
    )


class PriceSuggestion(BaseModel):
    """ML + cost-based price recommendation for artisan review."""

    suggested_price_inr: float = Field(ge=0)
    min_price_inr: float = Field(ge=0)
    max_price_inr: float = Field(ge=0)
    total_investment_inr: float = Field(ge=0)
    cost_floor_inr: float = Field(ge=0)
    model_used: Literal["ml_market_model", "cost_and_benchmark_fallback"]
    confidence: float = Field(ge=0.0, le=1.0)
    market_comparables_count: int = Field(ge=0)
    market_median_price_inr: float | None = Field(default=None, ge=0)
    rationale: str


class CatalogDraft(BaseModel):
    """Structured product information generated for artisan review."""

    title: str = Field(
        description="A concise, clear product name.",
        min_length=1,
        max_length=120,
    )
    description: str = Field(
        description="An appealing, truthful description based only on supplied details.",
        min_length=1,
        max_length=1500,
    )
    category: ProductCategory = Field(
        description="The best matching supported product category."
    )
    materials: list[str] = Field(
        description="Materials explicitly mentioned or clearly identified in the input."
    )
    tags: list[str] = Field(
        description="Relevant search keywords for discovering this product."
    )
    price_inr: float | None = Field(
        default=None,
        ge=0,
        description="Explicit sale price in INR only if stated by the artisan; otherwise null.",
    )
    investments: InvestmentBreakdown = Field(
        default_factory=InvestmentBreakdown,
        description="Extracted material, labor, packaging, and overhead details.",
    )
    price_suggestion: PriceSuggestion | None = Field(
        default=None,
        description="Recommended price range computed from investments and market data.",
    )


class CatalogGenerateRequest(BaseModel):
    """Input supplied by the artisan."""

    product_text: str = Field(
        min_length=5,
        max_length=4000,
        description="A rough product description, including voice-transcribed text.",
    )
    investments: InvestmentBreakdown | None = Field(
        default=None,
        description="Optional explicit investment breakdown overriding/augmenting extracted costs.",
    )


class PriceSuggestionRequest(BaseModel):
    """Request to compute an ML price suggestion for a draft or product."""

    title: str = Field(min_length=1, max_length=120)
    description: str = Field(default="", max_length=1500)
    category: ProductCategory = "other"
    materials: list[str] = Field(default_factory=list)
    investments: InvestmentBreakdown = Field(default_factory=InvestmentBreakdown)