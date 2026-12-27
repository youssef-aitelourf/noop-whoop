import ipaddress
from functools import lru_cache

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

Network = ipaddress.IPv4Network | ipaddress.IPv6Network


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore", populate_by_name=True)

    database_path: str = Field(default="/data/noop.db", alias="DATABASE_PATH")
    foods_path: str = Field(default="/data/foods.db", alias="FOODS_PATH")
    raw_dir: str = Field(default="/data/raw", alias="RAW_DIR")
    backups_dir: str = Field(default="/data/backups", alias="BACKUPS_DIR")
    backup_age_recipient: str = Field(default="", alias="BACKUP_AGE_RECIPIENT")
    session_ttl_days: int = Field(default=90, alias="SESSION_TTL_DAYS")
    trusted_proxies: str = Field(
        default="172.16.0.0/12,192.168.0.0/16,127.0.0.0/8,::1/128", alias="TRUSTED_PROXIES"
    )
    openrouter_api_key: str = Field(default="", alias="OPENROUTER_API_KEY")
    ai_model: str = Field(default="deepseek/deepseek-v4.1-flash-1214", alias="AI_MODEL")
    coach_model: str = Field(default="anthropic/claude-haiku-5.5", alias="COACH_MODEL")
    voice_model: str = Field(default="google/gemini-3.8-flash", alias="VOICE_MODEL")
    ai_requests_per_day: int = Field(default=300, alias="AI_REQUESTS_PER_DAY")
    # The deployed commit, set when the image is built.
    version: str = Field(default="dev", alias="NOOP_VERSION")

    def trusted_networks(self) -> tuple[Network, ...]:
        entries = (entry.strip() for entry in self.trusted_proxies.split(","))
        return tuple(ipaddress.ip_network(entry, strict=False) for entry in entries if entry)


@lru_cache
def get_settings() -> Settings:
    return Settings()
