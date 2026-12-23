# HumanVsMonsters project instructions

## Project

The gamemode lives in `gamemodes/humanvsmonsters/` and inherits Sandbox.
Keep that inheritance unless the user explicitly changes the requirement.
Read `gamemodes/humanvsmonsters/ARCHITECTURE.md` before structural changes.
Use the installed `glua` skill and its local API reference for GLua programming.
Use `graphify` for structural exploration when useful. Verify its results against source, especially dynamic hooks and includes.
Communicate with the user in Russian.

## Delegation

The coordinator uses GPT-6.1 Sol for ordinary implementation, task decomposition, integration and final validation.
Use GPT-6.3 Astra for architectural tasks. Select `hvm_architect` with medium reasoning by default for bounded designs and changes with understood dependencies. Routine changes do not need this role.
Select `hvm_architect_high` with high reasoning for especially difficult tasks involving several interacting systems, complex state transitions, persistence migrations, concurrency or unresolved architectural risks.
The coordinator selects the effort before spawning. If a medium task proves substantially harder, have the architect summarize the unresolved issues and hand them back for a high-effort follow-up.
After substantive code changes, delegate one independent review to `hvm_reviewer` on GPT-6 Luna with high reasoning. Documentation-only changes do not require a reviewer.
Use `hvm_ui_designer` on GPT-6.1 Sol with medium reasoning only when HTML prototyping is explicitly part of the planned work. Do not invoke it automatically for UI changes. Explain implementation options before a new UI migration or library dependency. Reuse the UI guide and existing art. Native UI fixes stay with the coordinator.
The reviewer reads code and reports findings without editing project files.
Give every agent a bounded scope, relevant requirements and a clear completion condition.
Assign disjoint file ownership when delegating edits. The coordinator handles shared entry points and integration.
Wait for the requested review, assess findings, fix confirmed issues and perform relevant checks before calling implementation complete.
Do not recursively spawn agents. Keep at most two subagents active.
Do not give every agent the full conversation when a concise task brief is sufficient.
If the current orchestration tool cannot select a named role, read its TOML instructions and explicitly select its model and reasoning when spawning. Never silently substitute models.
Report a model availability problem to the user and continue independent work.

## Token budget

The user prioritizes conserving usage. The coordinator owns agent selection and integration.
Handle small tasks directly. For substantive code changes, use one focused Luna review of the diff and relevant execution paths.
Do not run an architect and a reviewer on the same broad exploration by default. Give each a distinct question.
Send concise briefs with requirements, changed files, relevant interfaces and acceptance criteria. Avoid full-history forks unless genuinely needed.
Reuse useful results from existing agents. Follow up only on new changes, confirmed findings or unresolved risks.
Use Astra only when its architectural reasoning adds value. Default to medium and reserve high for the difficult cases described above.
Do not escalate to high merely because medium was tried. First assess whether a small follow-up or direct coordinator fix resolves the issue.
Use targeted source reads and local GLua references. Reuse an existing Graphify graph and update it only when needed.
Keep agent reports and user updates concise. Do not run agents for acknowledgements or documentation-only edits.
Do not promise a fixed usage saving or sufficient remaining allowance without actual account usage data.
For UI design, use one prototype pass and at most one focused correction pass per brief. Avoid repeated broad reference searches, fresh image generation or full-history forks unless requested. Report actual token usage only when exposed by tools; call counts do not measure token cost. Reassess the role if the user reports material pressure on their allowance.

## Configuration and UI conventions

Keep editable settings under gamemode/config/, split by gameplay, ui, server and per-map files. Core modules contain loading/logic rather than duplicate values. Server-only storage configuration must not be sent to clients. A map's camera and spawn lists belong together in config/maps/<map>.lua; use actual inspected coordinates and preserve Sandbox fallback for empty lists.
Class definitions are independent files discovered by the server; do not reintroduce a manually maintained class catalog. Send the authoritative manifest to clients before building the picker. Preserve custom player models and stable IDs.
Team Key in config/gameplay/teams.lua also names its class folder; derive categories from registered teams instead of maintaining a duplicate categories.lua. Round the actual artwork with a geometric stencil mask, including backgrounds in class details. Side-card names are larger than the selected title, wrap long names, and reserve measured height plus padding. Show an explicit message when ability alternatives are not configured.
The role carousel is bounded, without wrapping. Hide the arrow at each end. Animate the existing cards moving into their new positions, without crossfading duplicate ghost layers. Only the center card shows description/CTA; collapse that section under the picture as it leaves the center and expand it on arrival. Use rounded picture masks on faction cards. Place ability keys in a separate measured column and ability explanations/options in a dedicated lower panel. Keep the compact category caption under the character preview.
Abilities metadata describes actions; actual attacks require a SWEP or NPC/adapter implementation. Do not imply that changing a label implements a new attack.
Reuse ui/cl_components.lua and cl_theme.lua for native controls, sounds, geometry and transitions. Carousel edges fade the actual cards and their DModelPanel alpha before hiding. Entrance runs once per connection; brand stays text with the packaged Russo One font/license. Avoid generating a font for each animation frame or size.
Do not add striped/dark edge overlays to the carousel; the user wants card fading only. DrawBrand must preserve/restore DisableClipping around transformed centered text. Keep important shared UI fixes in the mini-library.
Everyday QMenu editing uses config/qmenu/blocked_models.lua and blocked_tools.lua. Advanced left/right tab IDs live separately in qmenu/tabs.lua. Enforce blacklists server-side, hide matching icons/tools without mutating registries, and allow bypass only via hvm_qmenu_bypass_blacklist (admin default), independently of hvm_spawnmenu.
Use the shared UI.PlayerEntity/PlayerModel for player portraits; controlled DrGBase/VJ NPCs must not expose the hidden proxy model. Overhead labels show the active class for friendly living players, follow the real body, and keep range/occlusion/render-pass checks. Keep DrawNameplate styling in the mini-library. Ammo config keys are engine ammo names (Buckshot for shotgun); validate them before granting and log invalid entries.
QMenu permissions live in config/gameplay/qmenu.lua and SAM QMenu; suicide is hvm_suicide under Others. Default users get only the two configured stock prop lists and the Tools tab, admins all section defaults. Always enforce model/section rules server-side, preserve Sandbox limits, class tool ownership and SAM admin-only weapons. Do not mutate saved player spawnlists. Preserve the small HVM bridge in SAM sh_restrictions.lua when updating SAM.

## Сообщения коммитов

Пишите заголовки и описания коммитов по-русски, понятно для коллеги и уведомлений Discord.
Первая строка — короткий понятный итог. Затем перечисляйте изменения без обязательных заголовков разделов: `+` для добавленного, `~` для изменённого и `-` для удалённого.
Пишите о результате для игроков и коллеги, без технического отчёта, названий тестов и раздела «Проверка». Подробности реализации включайте только когда они нужны для понимания изменения. Вставлять полный патч не требуется.
Описывайте фактический состав текущего коммита. Итоги прошлых обновлений в тестовом уведомлении помечайте отдельным разделом с исходным коммитом.
Проверки по-прежнему выполняйте и кратко сообщайте о них в чате или описании PR, различая Lua/mock и реальную игру. Discord показывает заголовок отдельно, добавления зелёным, изменения нейтральным серым (без `~` при отображении), удаления красным; проверочные разделы старых коммитов не отправляются.

## Implementation checks

Keep gameplay authority on the server. Validate client requests on the server.
Register new module paths in the ordered loader in `gamemode/shared.lua`.
Preserve existing behavior unless a change is part of the task.
Do not implement unfinished design ideas as settled requirements.
Use stable hook IDs and guard delayed callbacks against invalid players and stale state.
Run checks appropriate to the change. Clearly distinguish syntax checks, mocked API tests and actual in-game tests.
Graphify output is generated locally and excluded from Git.
Do not commit credentials, runtime data, databases or logs.
Commit or publish changes only when authorized by the user.
