---
status: superseded in part by ADR 0050 (formats, limits and transport)
---

# Chat attachments live with their chat and travel as ACP blocks when the harness accepts them

Chats (issue #492) let the user attach images and documents to a message. Run attachments (ADR 0030) are images only, delivered as file paths, and deleted when the run ends. A chat is kept until the user deletes it, and a later harness or Agent change may need to point at an earlier file again. So chat attachments need their own rules. ADR 0030 still governs run attachments unchanged.

## Decisions

- **Formats.** Images (PNG, JPEG, WebP, GIF, checked by file signature) and documents: PDF (checked by signature) and UTF-8 text files of any extension (checked by decoding).
- **Limits.** Per message, the ADR 0030 limits: at most 10 files, 10 MiB each, 25 MiB in total. A message may have attachments and no text.
- **Location and lifetime.** `<app data>/chats/<chat id>/attachments/`, outside every workspace, under generated names. The user's file name, MIME type and size are kept as display metadata. The files are kept as long as the chat exists and are deleted with it, best effort with a startup sweep for leftovers, as in ADR 0030.
- **Transport to the backend.** Inline in the send-message request, validated before anything is written, as in ADR 0030.
- **Delivery to the harness.** When the adapter's `promptCapabilities` advertise it, an image is sent as an ACP image block and a document as an embedded resource block. Otherwise the prompt lists the absolute paths and the session gets read access to the attachments folder, as run attachments do. The check is per attachment kind, so one message can mix both.
- **Paste and drop** sit behind the platform-neutral abstraction of ADR 0030 (ADR 0012).

## Considered options

- **File paths only (as runs do).** Simpler and works on every harness, but rejected because harnesses that accept ACP blocks see the content directly without spending a tool call.
- **Delete with the turn.** Rejected: a later harness change replays the conversation and must still be able to reference earlier files.
