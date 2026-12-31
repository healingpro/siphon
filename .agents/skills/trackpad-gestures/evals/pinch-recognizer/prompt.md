---
tags: [skill-creator]
max_turns: 60
timeout_seconds: 1800
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

i approved a roadmap item for a three finger pinch. write just the recognition part in src/pinch.blood: it takes frames of contacts (reuse Contact) and decides pinch in / pinch out vs a normal three finger swipe. pure logic with tests, dont hook it up to the event tap yet
