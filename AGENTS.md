<!-- AgentSuite:reference:begin -->
Read and follow the shared baseline at `~/GIT/AgentSuite/AGENTS.md` before working here.
If the checkout is elsewhere, locate `AgentSuite/AGENTS.md` beside this repository's main checkout.
The shared `dtp` and `tdtp` definitions, authorization, and installed result apply in every project and worktree; local lane details do not redefine them.
@~/GIT/AgentSuite/AGENTS.md
<!-- AgentSuite:reference:end -->

- BoardMind uses Godot 4.6 on all targets. Keep game rules in server/{chess,backgammon,mancala}.php and table membership in server/api.php.
- Update README.md with controls, files and rules.
- Run tools/test.sh against disposable loopback rooms only.
- Release from clean main with tools/dtp.sh and an untagged config/version.
- Same launch rules as GameMind: the app always opens on the lobby and draws a table only from a whole view; nothing stays open that the table no longer backs; `user://start.cfg` (`project_settings_override`) carries the theme `background` colour and window rect, kept as #0f1115 dark / #f6f5f2 light in palette.json, project.godot, the web `head_include` and tools/ios.sh. Tests set `App.start_path = ""`, `Session.path` to the cache folder and never touch real saves.
- Palette: the shared roles in palette/palette.json are GameMind's (copy, no shared data); only the board, piece and `key` roles are BoardMind's own.
