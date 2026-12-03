"""Application configuration loaded from environment variables.

Never hard-code production secrets here. See deployment/.env.example.
"""
import os
import secrets


class Settings:
    def __init__(self) -> None:
        self.env = os.getenv("APP_ENV", "development")  # development | test | production
        self.database_url = os.getenv("DATABASE_URL", "sqlite:///./data/school.db")
        secret = os.getenv("SECRET_KEY")
        if not secret:
            if self.env == "production":
                raise RuntimeError("SECRET_KEY must be set in production")
            secret = "dev-only-" + secrets.token_hex(16)
        self.secret_key = secret
        self.access_token_minutes = int(os.getenv("ACCESS_TOKEN_MINUTES", "720"))
        self.refresh_token_days = int(os.getenv("REFRESH_TOKEN_DAYS", "30"))
        # How long a mobile device may keep working offline before it must re-authenticate online.
        self.offline_grace_days = int(os.getenv("OFFLINE_GRACE_DAYS", "21"))
        self.activation_code_hours = int(os.getenv("ACTIVATION_CODE_HOURS", "72"))
        self.storage_dir = os.getenv("STORAGE_DIR", "./data/files")
        self.max_upload_mb = int(os.getenv("MAX_UPLOAD_MB", "80"))
        self.backup_key = os.getenv("BACKUP_KEY", "")  # Fernet key; required to create encrypted backups
        # Demo data is NEVER loaded in production, regardless of this flag.
        self.demo_mode = os.getenv("DEMO_MODE", "true" if self.env != "production" else "false").lower() == "true"
        if self.env == "production":
            self.demo_mode = False
        self.cors_origins = [o for o in os.getenv("CORS_ORIGINS", "*").split(",") if o]
        self.login_rate_limit = int(os.getenv("LOGIN_RATE_LIMIT", "10"))  # attempts / 5 min / ip+user


settings = Settings()
