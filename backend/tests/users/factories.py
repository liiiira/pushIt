import factory

from pushit.users.models import User


class UserFactory(factory.django.DjangoModelFactory):
    class Meta:
        model = User

    name = "Lyes B."
    email = factory.Sequence(lambda n: f"creator{n}@example.com")
    password = factory.django.Password("correct horse")
