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
