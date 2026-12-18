# original/ — put the original game files here

This folder is the **user-provided input** for a port. Place the original
title's files here (extracted game folder, `.xp3` archive, scripts, images,
audio, fonts, manuals, etc.). The agent reads from this folder; it does not
download or guess the original data.

- Contents other than this README, `.gitignore` and `.gdignore` are ignored by
  git and by Godot (`.gdignore`), and are excluded from exports.
- Treat this folder as read-only source material: do not edit or move files in
  it; the per-title converter writes to `game/data/` and `game/assets/`.
- If this folder is empty, the agent should ask you to place the game files here
  before starting the port.
