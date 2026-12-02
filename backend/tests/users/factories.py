import factory

from pushit.users.models import User


class UserFactory(factory.django.DjangoModelFactory):
    class Meta:
        model = User
        skip_postgeneration_save = True

    name = "Lyes B."
    email = factory.Sequence(lambda n: f"creator{n}@example.com")
    password = factory.PostGenerationMethodCall("set_password", "correct horse")
