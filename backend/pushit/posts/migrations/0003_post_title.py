"""The post's own title. Until now YouTube's copy held it; it moves to the
post, and copies keep no title."""

from django.db import migrations, models


def move_titles(apps, schema_editor) -> None:
    post_model = apps.get_model("posts", "Post")
    for post in post_model.objects.exclude(copies=[]).iterator():
        youtube = next((c for c in post.copies if c.platform == "youtube"), None)
        post.title = ((youtube and youtube.title) or "").strip()[:100]
        post.copies = [
            type(c)(c.platform, None, c.text) for c in post.copies
        ]
        post.save(update_fields=["title", "copies"])


class Migration(migrations.Migration):
    dependencies = [
        ("posts", "0002_publishing"),
    ]

    operations = [
        migrations.AddField(
            model_name="post",
            name="title",
            field=models.CharField(blank=True, default="", max_length=100),
        ),
        migrations.RunPython(move_titles, migrations.RunPython.noop),
    ]
