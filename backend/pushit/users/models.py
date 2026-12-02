from typing import Any, ClassVar

from django.contrib.auth.base_user import AbstractBaseUser, BaseUserManager
from django.contrib.auth.models import PermissionsMixin
from django.db import models
from django.db.models.functions import Lower

from pushit.core.models import BaseModel


class UserManager(BaseUserManager["User"]):
    def create_user(
        self, email: str, name: str, password: str | None = None, **extra: Any
    ) -> "User":
        if not email:
            message = "A user needs an email."
            raise ValueError(message)
        user = self.model(email=self.normalize_email(email), name=name, **extra)
        user.set_password(password)
        user.save(using=self._db)
        return user

    def create_superuser(
        self, email: str, name: str, password: str | None = None, **extra: Any
    ) -> "User":
        extra.update(is_staff=True, is_superuser=True, is_email_verified=True)
        return self.create_user(email, name, password, **extra)


class User(AbstractBaseUser, PermissionsMixin, BaseModel):
    """A creator. Signs in with email and password, or with Google."""

    email = models.EmailField(unique=True)  # plus case-insensitive below
    name = models.CharField(max_length=150)
    is_email_verified = models.BooleanField(default=False)
    # IANA name sent by the app; "this month" for usage is in this zone (API.md §1).
    time_zone = models.CharField(max_length=64, default="UTC")
    is_active = models.BooleanField(default=True)
    is_staff = models.BooleanField(default=False)

    objects: ClassVar[UserManager] = UserManager()

    USERNAME_FIELD = "email"
    EMAIL_FIELD = "email"
    REQUIRED_FIELDS: ClassVar[list[str]] = ["name"]

    class Meta:
        constraints: ClassVar[list] = [
            models.UniqueConstraint(Lower("email"), name="users_email_unique_ci"),
        ]

    def __str__(self) -> str:
        return self.email
