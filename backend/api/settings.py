"""API settings, read from environment variables or a .env file.

Example .env:
    UDDHARNOW_PORT=8000
    UDDHARNOW_CORS_ORIGINS=["http://localhost:5000","https://uddharnow.example.com"]
"""

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="UDDHARNOW_", env_file=".env", extra="ignore")

    host: str = "0.0.0.0"  # listen on every network card, so phones on the hotspot can connect
    port: int = 8000
    cors_origins: list[str] = ["*"]  # tighten on the VPS
    triage_engine: str = "rule"
    load_graph: bool = True
    auto_reopen_seconds: int = 60  # how often closed roads are re-checked
    web_dir: str = ""  # folder of the Flutter web build to serve at /, if any
