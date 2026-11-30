from __future__ import annotations

from dataclasses import dataclass
import math
import statistics
import time
from typing import Any

import httpx
import numpy as np
from sklearn.compose import ColumnTransformer
from sklearn.ensemble import HistGradientBoostingRegressor
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder

from app.core.config import get_settings
from app.dependencies.auth import AuthenticatedContext
from app.schemas.catalog import (
    InvestmentBreakdown,
    PriceSuggestion,
    ProductCategory,
)
from app.services.profile_service import get_artisan_profile


# Cold-start market anchors (INR) per category when historical comps are sparse.
# Used only as a baseline prior; ML trains on actual catalog/market rows when available.
CATEGORY_MARKET_PRIORS: dict[str, tuple[float, float]] = {
    # (default_hourly_labor_inr, typical_market_median_inr)
    "pottery": (90.0, 650.0),
    "textiles": (100.0, 1200.0),
    "weaving": (110.0, 1800.0),
    "woodwork": (110.0, 1400.0),
    "metalwork": (120.0, 1500.0),
    "jewelry": (110.0, 950.0),
    "paintings": (120.0, 1600.0),
    "other": (90.0, 800.0),
}


@dataclass
class _CachedModel:
    fitted_at: float
    pipeline: Pipeline
    sample_count: int


_MODEL_CACHE: _CachedModel | None = None
_CACHE_TTL_SECONDS = 300.0


def _round_inr(amount: float) -> float:
    return float(max(0, round(amount / 10.0) * 10))


def compute_total_investment(
    investments: InvestmentBreakdown,
    category: ProductCategory,
) -> tuple[float, float]:
    """Return (total_investment_inr, effective_hourly_rate_inr)."""
    default_rate, _ = CATEGORY_MARKET_PRIORS.get(
        category, CATEGORY_MARKET_PRIORS["other"]
    )
    hourly_rate = (
        investments.labor_rate_inr_per_hr
        if investments.labor_rate_inr_per_hr is not None
        else default_rate
    )
    labor_cost = max(0.0, investments.labor_hours) * max(0.0, hourly_rate)
    total = (
        max(0.0, investments.materials_cost_inr)
        + labor_cost
        + max(0.0, investments.packaging_cost_inr)
        + max(0.0, investments.overhead_cost_inr)
    )
    return round(total, 2), round(hourly_rate, 2)


async def _fetch_market_comparables(
    context: AuthenticatedContext,
    category: ProductCategory,
) -> tuple[list[dict[str, Any]], list[float]]:
    """Fetch priced catalog products from Supabase as market/catalog comps."""
    settings = get_settings()
    headers = {
        "apikey": settings.supabase_publishable_key,
        "Authorization": f"Bearer {context.access_token}",
    }

    rows: list[dict[str, Any]] = []
    try:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.get(
                f"{settings.supabase_url.rstrip('/')}/rest/v1/products",
                headers=headers,
                params={
                    "select": "category,title,description,price,status",
                    "price": "gt.0",
                    "order": "updated_at.desc",
                    "limit": "200",
                },
            )
            if resp.is_success and resp.content:
                parsed = resp.json()
                if isinstance(parsed, list):
                    rows = [
                        r for r in parsed
                        if isinstance(r, dict)
                        and isinstance(r.get("price"), (int, float))
                        and float(r["price"]) > 0
                    ]
    except httpx.RequestError:
        rows = []

    category_prices = [
        float(r["price"])
        for r in rows
        if str(r.get("category", "other")) == category
    ]
    return rows, category_prices


def _fit_ml_model(rows: list[dict[str, Any]]) -> Pipeline | None:
    """Train a regression pipeline on priced items with rich text/category features."""
    valid_rows = [
        r for r in rows
        if str(r.get("title", "")).strip() and float(r["price"]) > 0
    ]
    if len(valid_rows) < 12:
        return None

    now = time.monotonic()
    global _MODEL_CACHE
    if (
        _MODEL_CACHE is not None
        and (now - _MODEL_CACHE.fitted_at) < _CACHE_TTL_SECONDS
        and _MODEL_CACHE.sample_count == len(valid_rows)
    ):
        return _MODEL_CACHE.pipeline

    texts = [
        f"{r.get('title', '')} {r.get('description', '')}".strip()
        for r in valid_rows
    ]
    categories = [[str(r.get("category", "other"))] for r in valid_rows]
    # Log-target regression stabilizes skewed handmade/craft prices.
    y = np.array(
        [math.log1p(float(r["price"])) for r in valid_rows],
        dtype=np.float64,
    )

    # Combine category one-hot + text TF-IDF into a feature matrix.
    cat_encoder = OneHotEncoder(handle_unknown="ignore", sparse_output=False)
    x_cat = cat_encoder.fit_transform(categories)

    tfidf = TfidfVectorizer(max_features=120, ngram_range=(1, 2))
    x_txt = tfidf.fit_transform(texts).toarray()

    x_train = np.hstack([x_cat, x_txt])

    model = HistGradientBoostingRegressor(
        max_iter=80,
        max_depth=4,
        min_samples_leaf=3,
        learning_rate=0.08,
        random_state=42,
    )
    model.fit(x_train, y)

    # Wrap encoder + vectorizer + regressor in a lightweight object.
    bundle = _MlPricingBundle(
        cat_encoder=cat_encoder,
        tfidf=tfidf,
        regressor=model,
    )
    _MODEL_CACHE = _CachedModel(
        fitted_at=now,
        pipeline=bundle,  # type: ignore[arg-type]
        sample_count=len(valid_rows),
    )
    return bundle  # type: ignore[return-value]


class _MlPricingBundle:
    def __init__(
        self,
        cat_encoder: OneHotEncoder,
        tfidf: TfidfVectorizer,
        regressor: HistGradientBoostingRegressor,
    ) -> None:
        self.cat_encoder = cat_encoder
        self.tfidf = tfidf
        self.regressor = regressor

    def predict_inr(self, title: str, description: str, category: str) -> float:
        x_cat = self.cat_encoder.transform([[category]])
        x_txt = self.tfidf.transform([f"{title} {description}".strip()]).toarray()
        x_feat = np.hstack([x_cat, x_txt])
        log_pred = float(self.regressor.predict(x_feat)[0])
        return max(0.0, math.expm1(log_pred))


async def suggest_product_price(
    context: AuthenticatedContext,
    *,
    title: str,
    description: str,
    category: ProductCategory,
    materials: list[str],
    investments: InvestmentBreakdown,
) -> PriceSuggestion:
    total_investment, hourly_rate = compute_total_investment(investments, category)
    margin_multiplier = 1.0 + (max(0.0, investments.desired_margin_pct) / 100.0)
    cost_floor = total_investment * margin_multiplier

    market_rows, category_prices = await _fetch_market_comparables(
        context, category
    )

    profile = None
    try:
        profile = await get_artisan_profile(context)
    except Exception:
        profile = None

    prior_rate, prior_market_price = CATEGORY_MARKET_PRIORS.get(
        category, CATEGORY_MARKET_PRIORS["other"]
    )
    _ = prior_rate  # Already accounted for in compute_total_investment.

    market_median = (
        float(statistics.median(category_prices))
        if category_prices
        else prior_market_price
    )

    ml_bundle = _fit_ml_model(market_rows)
    enriched_desc = " ".join(
        [description, " ".join(materials), profile.get("craft", "") if profile else ""]
    ).strip()

    if ml_bundle is not None:
        ml_market_price = ml_bundle.predict_inr(title, enriched_desc, category)
        # Blend model output with observed category median for stability.
        market_anchor = (0.65 * ml_market_price) + (0.35 * market_median)
        model_used = "ml_market_model"
        confidence = min(0.92, 0.55 + (len(category_prices) * 0.03))
    else:
        market_anchor = market_median
        model_used = "cost_and_benchmark_fallback"
        confidence = min(0.65, 0.35 + (len(category_prices) * 0.03))

    # Suggested price respects artisan investment floor while incorporating market signals.
    if total_investment > 0:
        raw_suggested = max(cost_floor, (0.55 * cost_floor) + (0.45 * market_anchor))
    else:
        raw_suggested = max(market_anchor, 100.0)

    suggested = _round_inr(raw_suggested)
    min_price = _round_inr(max(total_investment, suggested * 0.85))
    max_price = _round_inr(max(suggested * 1.2, min_price + 50.0))

    if total_investment > 0:
        rationale = (
            f"Investment is ~₹{round(total_investment)} "
            f"(materials ₹{round(investments.materials_cost_inr)}, "
            f"{investments.labor_hours:g}h @ ₹{round(hourly_rate)}/h). "
            f"Comparable {category} market reference is ~₹{round(market_anchor)}."
        )
    else:
        rationale = (
            f"No cost breakdown entered yet; estimated from {category} "
            f"market comps (~₹{round(market_anchor)}). Add material/labor "
            f"costs for a cost-protected recommendation."
        )

    return PriceSuggestion(
        suggested_price_inr=suggested,
        min_price_inr=min_price,
        max_price_inr=max_price,
        total_investment_inr=_round_inr(total_investment),
        cost_floor_inr=_round_inr(cost_floor),
        model_used=model_used,  # type: ignore[arg-type]
        confidence=round(confidence, 2),
        market_comparables_count=len(category_prices),
        market_median_price_inr=_round_inr(market_median),
        rationale=rationale,
    )