# AnxiousVim-RS · Chapter 5 lab

Read the accompanying chapter in `chapter-05.md`. The exercises target the
[Chapter 4 baseline](https://github.com/AnXi0usCat/anxiousvim-rs/tree/0500d26fcba412f108e66310f4c2ad4bdedd3d21).
Unpack the lab outside your Neovim configuration. Run the commands below from
the extracted `chapter5-lab` directory.

## Running the lab

Use Python 3.9+ and Git. No Python packages are required.

```bash
python3 -B -m unittest -v
```

The test suite injects model responses and mocks the HTTP transport: it needs no internet and no live model, and the lock-checker tests use temporary local Git repositories.

## Live model run

The factory supports live model calls only; follow §5.31 for the server.

```bash
python3 factory.py --base-url http://127.0.0.1:8000/v1 --model <model-name>
```

For a server that requires authentication, add `--vllm_api_key <key>`; requests then carry `Authorization: Bearer <key>`. The key is never written to the run log.

It contacts your specified vLLM server and sends the small built-in fixture and the proposed diff. A run that reaches human review exits 0, changes requested exits 1, and anything the controller cannot verify exits 2. It cannot edit the project, run commands from model output, open PRs or merge. It makes at most two requests. It is a teaching example. It does not verify a real GitHub review, persist job state, schedule work or implement a general-purpose agent harness.

## Integration order

The `reference/` directory is a collection of proposed additions, **not a replacement project**. Apply deliberately in a learning branch. Avoid copying whole directories over your configuration.

1. §5.6–5.10 — Record a tested compiler version. Compare the guard with your init.lua, add the probe and the core assertion.
2. §5.11–5.16 — Copy the new native-tests crate and test-native-rust.sh. Generate and commit its own Cargo.lock using the pinned toolchain.
3. §5.19 — Append the manager-addition.rs fragment to the existing manager.rs, add the re-export in plugins/mod.rs and insert the core-only hook in lib.rs. Add scripts/export-catalog.lua. Rebuild.
4. §5.20 — Copy prepare-plugins.sh and verify-plugin-lock.py. Use a new cache path outside the checkout. Verify copied positive-case lockfiles in the existing runners.
5. §5.21–5.23 — Review language provisioning before running it. Copy install-neovim.sh. Obtain and review both release digests separately. Commit the checksum file alongside the workflow only after reviewing prerequisites. The hidden directory reference/.github contains the CI example.
6. §5.25 — Copy the optional benchmark-startup.py. Its full mode requires a verified plugin cache.
7. §5.34–5.35 — Read prompts/ and create a real packet from your approved Git revision. The prompts are for manual use and have no ambient authority.

No toolchain version, dependency lockfile or release checksum has been invented.
The reference code expects you to generate or review these in the environment
where you will use them. The test suite runs without a model and tests the controller and verifier.
The reference Rust crate, Neovim integration, installer downloads, hosted CI
matrix and your model endpoint require separate verification.
