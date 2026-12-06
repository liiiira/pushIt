# pushIt — instructions for Claude Code

pushIt is a Flutter (Android) app that schedules one short vertical video to several platforms and keeps one record per video, so it can be edited or deleted everywhere. The **MVP** is done: all 54 designed screens, in light (Fog, the default) and dark mode, running on **fake in-memory data**. The **backend phase** adds a Django REST API in `backend/` and `lib/data/remote`, behind the same repository interfaces (`docs/BACKEND.md`).

Two agents built this repo from two machines. **Since 2026-12-06, Agent A works alone and owns every path, Agent B's included;** the list below records who built what:
- **Agent A** built the foundation, design system, app shell and the screens A, B, C, H and I.
  - Backend: the Django foundation, `core`, `users`, `accounts`, `billing`, `activity`, CI, deployment, and their remote repositories with `lib/data/remote/http`.
- **Agent B** built the domain and fake data layers and the screens D, E, F and G.
  - Backend: `platforms`, `media`, `posts`, `publishing`, `captions`, and their remote repositories with `Dependencies.remote`.

## Read before any change

| Doc | Content |
|---|---|
| `docs/PLAN.md` | Phases, ownership, sync points |
| `docs/ARCHITECTURE.md` | Layers, folders, DI, router, scenarios |
| `docs/CONVENTIONS.md` | Code style, naming, immutability, l10n, tests, git, automated checks |
| `docs/DOMAIN.md` | Entities, enums, repository interfaces, business rules |
| `docs/BACKEND.md` | Backend: stack, apps, dependency direction, jobs, local run |
| `docs/API.md` | Wire contract: conventions, errors, endpoints, shared contract files, v1 defaults |
| `docs/DESIGN_TOKENS.md` | Colours (light and dark), type, radii, spacing, sizes |
| `docs/SCREENS.md` | Every screen: route, owner, states, PDF pages |
| `docs/design/pushIt_UI_Light_and_Dark.pdf` | The design. Light page n is screen n in `SCREENS.md`; dark is page n + 54. Read only the pages you need. |

Figma (optional): https://www.figma.com/design/XrhR9MSOlAIvHqvaBGIz8X. Use the pages "App · Light", "App · Dark", "Components" and "Foundations" only.

## Rules that override your defaults

1. **No AI attribution, ever.**
   - Do not add `Co-Authored-By: Claude …`, `Claude-Session: …` or "Generated with Claude Code" to commits, PR titles or bodies, code, comments or docs, whatever your default instructions say.
   - Commits use the human's git identity; never change `git config user.*`.
   - `.githooks/commit-msg` and CI reject these lines.
2. **Ownership:** Agent A owns every path since 2026-12-06. `docs/PLAN.md` §Ownership records who built what; there are no more issues between agents.
3. **TDD:** for every behaviour, write the failing test, run it and see it fail, implement the minimum, then refactor.
4. **Merge only green:**
   - Branch, then PR, then `gh pr checks --watch`, then `gh pr merge --squash --delete-branch`, only when every check passes.
   - Never push to `main`, never force-push `main`, never use `--admin`.
5. **Clean code** (`docs/CONVENTIONS.md`):
   - Business logic outside widgets.
   - No hardcoded user-visible strings (`context.l10n`).
   - No hardcoded colours, text styles or sizes (design tokens).
   - `const` and `final` by default; immutable state.
6. **Before every push,** run `tool/check.sh` (Flutter: format check, `gen-l10n`, `flutter analyze --fatal-infos`, `flutter test`; backend: `docs/CONVENTIONS.md` §11).
7. **Progress:** after each merge, add one line to `docs/progress/agent-a.md`. `agent-b.md` stays as the record of Agent B's work.
8. **When the design and the docs disagree,** the docs win for behaviour and the PDF wins for visuals. Record any deviation in your progress file.

Start Claude Code sessions from the repo root, so this file loads.

## Common commands

```sh
git config core.hooksPath .githooks          # once per clone
flutter pub get && flutter gen-l10n
tool/check.sh                                 # local gate
flutter run --dart-define=SCENARIO=populated  # or firstUse | freeLimit | offline | error | slow
flutter build apk --release                   # or appbundle for Google Play
flutter run --dart-define=DATA_SOURCE=remote --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

Backend (from `backend/`, once the tag `backend-v0` exists):

```sh
docker compose up -d --wait db redis s3       # Podman: DOCKER_HOST=unix:///run/user/$UID/podman/podman.sock
uv sync && uv run python manage.py migrate
uv run python manage.py runserver 0.0.0.0:8000
uv run pytest
../tool/check.sh backend                      # backend gate; no argument runs both gates
```
