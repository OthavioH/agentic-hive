---
status: accepted
---

# Chat attachments accept any file type

ADR 0039 accepted only images, PDF and UTF-8 text. Users also want to attach videos, archives and office files, which no harness takes as a prompt block but which an agent may open with its own tools. This supersedes the "Formats", "Limits" and "Transport to the backend" bullets of ADR 0039; the rest stands.

## Decision

- Any file is accepted. Images, PDF and text keep their delivery as ACP blocks. Every other type is delivered as a path in the chat's attachments folder.
- At most 10 files per message. Images, PDF and text are limited to 10 MiB each and 25 MiB together. Other files are limited to 100 MiB each and do not count toward the 25 MiB.
- Files chosen from disk are sent to the backend as a path, and the backend validates and copies them. Only clipboard images travel inline. Sending 100 MiB as base64 inside JSON would hold several copies in memory, and both processes run on the same machine as the same user.
