---
description: git add . + commit con mensaje claro en español + git push -u origin main
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git add:*), Bash(git commit:*), Bash(git push:*), Bash(git branch:*), Bash(git rev-parse:*)
argument-hint: "[pista opcional para el mensaje]"
---

Sube todos los cambios actuales a GitHub en la rama `main`.

Pista del usuario para el mensaje (puede estar vacía): $ARGUMENTS

Pasos, en este orden:

1. Ejecuta `git status --short`, `git diff --stat`, `git diff` y `git log --oneline -5` para entender qué cambió y el estilo de los commits anteriores.
2. Si no hay cambios, dilo y termina.
3. Revisa que no se suban secretos: archivos `.env`, `*.keystore`, `*.jks`, `key.properties`, `credentials*.json`, `.claude/settings.local.json`, tokens o contraseñas dentro del diff. Si aparece alguno, **no hagas commit**: avisa qué archivo es y detente.
4. Ejecuta `git add .`
5. Escribe el mensaje del commit **en español**, entendible para alguien que no vio el código:
   - Primera línea: máximo 72 caracteres, qué cambia para el usuario de la app (ej. "Tracking: el GPS ya no se pierde con datos móviles").
   - Línea en blanco y luego 2–5 viñetas con el porqué y los cambios principales (archivos o módulos tocados).
   - No inventes cambios que no estén en el diff.
   - Termina con la línea: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
6. Haz el commit con un heredoc para respetar los saltos de línea:
   `git commit -F - <<'EOF'` … `EOF`
7. Ejecuta `git push -u origin main`. Si la rama actual no es `main`, avisa y pregunta antes de empujar.
8. Si el push es rechazado (el remoto tiene commits nuevos), **no uses `--force`**: informa el error y sugiere `git pull --rebase origin main`.
9. Al final muestra el mensaje del commit usado y el hash corto (`git log --oneline -1`).
