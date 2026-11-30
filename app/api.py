"""FastAPI-приложение: HTTP-интерфейс над ML-моделью."""
from fastapi import FastAPI, HTTPException

from app.monitor import install
from app.notification_client import NotificationIntegrationError, notification_ready
from app.prediction.service import predict_and_notify
from app.schemas import PredictRequest, PredictResponse
from src import model_service

app = FastAPI(
    title="ML Integration API",
    description="HTTP-сервис классификации Iris",
    version="1.0.0",
)


install(app, "prediction")


@app.get("/health", tags=["system"])
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/ready", tags=["system"])
def ready() -> dict[str, str]:
    try:
        model_service._load_model()
    except (OSError, ValueError) as exc:
        raise HTTPException(status_code=503, detail="model_unavailable") from exc
    if not notification_ready():
        raise HTTPException(status_code=503, detail="notification_service_unavailable")
    return {"status": "ready"}


@app.post("/predict", response_model=PredictResponse, tags=["ml"])
def predict(request: PredictRequest) -> PredictResponse:
    """Предсказание вида Iris по четырём признакам."""
    features = [[
        request.sepal_length,
        request.sepal_width,
        request.petal_length,
        request.petal_width,
    ]]

    try:
        predicted_class, class_name = predict_and_notify(features)
    except FileNotFoundError as exc:
        raise HTTPException(status_code=503, detail="model_unavailable") from exc

    except NotificationIntegrationError as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc

    return PredictResponse(
        prediction=predicted_class,
        class_name=class_name,
    )
