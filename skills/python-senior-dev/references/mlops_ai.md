# MLOps, AI & LLM Patterns Reference

## BentoML v1.4+ deployment

```python
# src/my_project/serving/service.py
import bentoml
from pydantic import BaseModel
from my_project.domain.model import PredictionInput, PredictionOutput

@bentoml.service(
    resources={"cpu": "2", "memory": "2Gi"},
    traffic={"timeout": 30},
)
class MyModelService:
    model_ref = bentoml.sklearn.get("my_model:latest")

    def __init__(self) -> None:
        self.model = self.model_ref.load_model()

    @bentoml.api
    def predict(self, input_data: PredictionInput) -> PredictionOutput:
        features = input_data.to_numpy()
        prediction = self.model.predict(features)
        return PredictionOutput(label=prediction[0], confidence=0.95)
```

### Save model to BentoML store
```python
import bentoml
from sklearn.pipeline import Pipeline

def save_trained_model(pipeline: Pipeline, model_name: str) -> bentoml.Model:
    return bentoml.sklearn.save_model(
        model_name,
        pipeline,
        metadata={"framework": "sklearn", "version": "1.0.0"},
        signatures={"predict": {"batchable": True}},
    )
```

### Build and deploy
```bash
bentoml build                            # creates Bento archive
bentoml containerize my_service:latest   # Docker image
bentoml serve my_project.serving.service:MyModelService --reload  # dev
```

## MLOps lifecycle

```
Data → Feature Engineering → Training → Evaluation → Registry → Serving
  ↑                                           |
  └───────── Monitoring & retraining ─────────┘
```

### Scikit-learn pipeline (data leakage prevention)
```python
from sklearn.pipeline import Pipeline
from sklearn.model_selection import cross_val_score
import numpy as np

def build_and_evaluate(X_train, y_train, pipeline: Pipeline) -> dict:
    scores = cross_val_score(pipeline, X_train, y_train, cv=5, scoring="f1_macro")
    return {
        "mean_f1": float(np.mean(scores)),
        "std_f1": float(np.std(scores)),
    }
```

### Experiment tracking pattern
```python
from dataclasses import dataclass, field
from datetime import datetime
import json
from pathlib import Path

@dataclass
class ExperimentRun:
    name: str
    params: dict
    metrics: dict = field(default_factory=dict)
    timestamp: str = field(default_factory=lambda: datetime.now().isoformat())

    def save(self, output_dir: Path) -> None:
        output_dir.mkdir(parents=True, exist_ok=True)
        run_file = output_dir / f"{self.name}_{self.timestamp}.json"
        run_file.write_text(json.dumps(self.__dict__, indent=2))
```

## LLM patterns

### Structured output with Pydantic
Always define a Pydantic schema for LLM responses crossing a boundary.
```python
from pydantic import BaseModel
import anthropic

class ExtractedEntity(BaseModel):
    name: str
    entity_type: str
    confidence: float

class ExtractionResponse(BaseModel):
    entities: list[ExtractedEntity]
    raw_text: str

def extract_entities(text: str, client: anthropic.Anthropic) -> ExtractionResponse:
    message = client.messages.create(
        model="claude-opus-4-5",
        max_tokens=1024,
        messages=[{"role": "user", "content": build_extraction_prompt(text)}],
    )
    response_text = message.content[0].text
    return ExtractionResponse.model_validate_json(response_text)
```

### Prompt templating — no f-string soup
```python
# src/my_project/prompts/templates.py
from string import Template
from pathlib import Path
import tomllib

def load_prompt_template(name: str) -> Template:
    """Load prompt from TOML file to keep prompts out of code."""
    prompts_path = Path("src/my_project/prompts") / f"{name}.toml"
    with prompts_path.open("rb") as f:
        data = tomllib.load(f)
    return Template(data["template"])

def render_extraction_prompt(text: str, entity_types: list[str]) -> str:
    template = load_prompt_template("entity_extraction")
    return template.substitute(
        text=text,
        entity_types=", ".join(entity_types),
    )
```

```toml
# src/my_project/prompts/entity_extraction.toml
template = """
Extract entities of these types: $entity_types

Text:
$text

Respond ONLY with valid JSON matching this schema:
{"entities": [{"name": str, "entity_type": str, "confidence": float}], "raw_text": str}
"""
```

### LLM evaluation frameworks

Use **`deepeval`** for unit-testing LLM outputs:
```python
from deepeval import assert_test
from deepeval.metrics import AnswerRelevancyMetric, FaithfulnessMetric
from deepeval.test_case import LLMTestCase

def test_extraction_relevancy():
    test_case = LLMTestCase(
        input="Extract companies from: Apple and Google announced...",
        actual_output=run_extraction("Apple and Google announced..."),
        expected_output='{"entities": [{"name": "Apple", ...}, ...]}',
    )
    assert_test(test_case, [AnswerRelevancyMetric(threshold=0.8)])
```

Use **`ragas`** for RAG pipeline evaluation (faithfulness, context recall, context precision).

### Async LLM calls with rate limiting
```python
import asyncio
import anthropic
from loguru import logger

async def batch_process_with_limit(
    texts: list[str],
    client: anthropic.AsyncAnthropic,
    concurrency_limit: int = 5,
) -> list[str]:
    semaphore = asyncio.Semaphore(concurrency_limit)

    async def process_one(text: str) -> str:
        async with semaphore:
            message = await client.messages.create(
                model="claude-opus-4-5",
                max_tokens=512,
                messages=[{"role": "user", "content": text}],
            )
            return message.content[0].text

    tasks = [process_one(text) for text in texts]
    return await asyncio.gather(*tasks)
```

## Visualization — WSL safe

```python
import matplotlib.pyplot as plt
import matplotlib
matplotlib.use("Agg")   # non-interactive backend, required on WSL

def plot_training_curve(
    train_scores: list[float],
    val_scores: list[float],
    output_path: str = "outputs/training_curve.png",
) -> None:
    fig, ax = plt.subplots(figsize=(10, 6))
    ax.plot(train_scores, label="Train")
    ax.plot(val_scores, label="Validation")
    ax.set_xlabel("Epoch")
    ax.set_ylabel("Score")
    ax.legend()
    fig.tight_layout()
    fig.savefig(output_path, dpi=150)
    plt.close(fig)                        # always close to free memory
```

For interactive plots, use Plotly → export as HTML:
```python
import plotly.express as px

def interactive_scatter(df, output_path: str = "outputs/scatter.html") -> None:
    fig = px.scatter(df, x="feature_1", y="target", color="label")
    fig.write_html(output_path)
```

## Data validation — Pandera

```python
import pandera as pa
from pandera import Column, DataFrameSchema

features_schema = DataFrameSchema({
    "age": Column(float, pa.Check.ge(0)),
    "score": Column(float, pa.Check.between(0.0, 1.0)),
    "label": Column(str, pa.Check.isin(["positive", "negative"])),
})

def validate_features(df) -> None:
    features_schema.validate(df)   # raises SchemaError on violation
```

## numpy/pandas vectorization

```python
import numpy as np
import pandas as pd

# Bad — Python loop, O(n) Python overhead
scores = [compute_score(row) for _, row in df.iterrows()]

# Good — vectorized, runs in C
df["score"] = df["feature_a"] * 0.4 + df["feature_b"] * 0.6

# Good — numpy ufunc
normalized = (arr - arr.mean()) / arr.std()

# Good — apply only when truly needed (complex row logic)
df["result"] = df.apply(lambda row: complex_fn(row["a"], row["b"]), axis=1)
```
