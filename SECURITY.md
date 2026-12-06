# Security

This repository is public, so everything about a request is kept out of public view:

- **Logs.** The workflow reads the request from the event file (not from step `env:`, which GitHub prints) and logs
  only the request id, the status and whether it failed. URLs, headers, bodies and answers never appear.
- **Answers (clients).** The answer is uploaded as the `result` artifact and the client deletes it as soon as it has
  read it (retention is 1 day as a fallback). Until then, anyone signed in to GitHub could download it — avoid relaying
  secrets you can't afford to leak while the repository is public, or make it private.
- **Answers (test page).** The page sends a one-time AES-256 key with its request; the runner encrypts the answer with
  it before writing it to the `results` branch, so the repository and its history only ever hold ciphertext. The page
  deletes the file after reading it.
- **Matching.** Each request has a random id and its run is named `relay <id>`, so parallel requests never receive each
  other's answer.
- **Input checks.** Only `http(s)://` URLs and standard methods; timeouts are capped; header values with line breaks are
  dropped.
- **Tokens.** Never put a token in code or in this repository. Use a fine-grained token limited to this repository.

Found a problem? Open an issue without secrets, or contact the owner privately.
