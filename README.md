# solana-devnet-tools

Small, dependency-free shell tools for Solana devnet.

## `drip-airdrop.sh`

Devnet faucets cap how much SOL you get per request and per time window, so
asking for a pile of SOL at once mostly earns you HTTP 429s. This script plays
the long game instead: it requests a small airdrop, waits 5–15 minutes with
jitter (backing off exponentially while the faucet keeps refusing), and repeats
until the address holds a target balance. Start it in tmux, come back to a
funded account.

### Requirements

- [Solana CLI](https://solana.com/docs/intro/installation) (`solana` on PATH)
- bash 4+

### Usage

```text
./drip-airdrop.sh <RECIPIENT_ADDRESS> <TARGET_SOL> [AMOUNT_PER_REQUEST]
```

Fund your configured wallet up to 10 SOL, 2 SOL at a time:

```sh
./drip-airdrop.sh "$(solana address)" 10
```

The script exits 0 once `solana balance` reports at least `TARGET_SOL`, and
logs every attempt with a timestamp. Tune it with environment variables:

| Variable      | Default | Meaning                                          |
| ------------- | ------- | ------------------------------------------------ |
| `RPC_URL`     | `devnet`| Cluster moniker or URL passed to `--url`         |
| `MIN_SLEEP`   | `300`   | Minimum seconds between attempts                 |
| `MAX_SLEEP`   | `900`   | Maximum seconds between attempts (before backoff)|
| `BACKOFF_CAP` | `3600`  | Hard ceiling on any single wait                  |

### The devnet faucet landscape

`solana airdrop` hits the public devnet faucet, which is capped per request and
aggressively rate-limited per IP and address — limits change without notice.
The official web faucet, [faucet.solana.com](https://faucet.solana.com), allows
a couple of requests per 8 hours and raises limits if you sign in with GitHub;
RPC providers (QuickNode, Chainstack, …) run their own faucets, and
`solana-test-validator` gives unlimited SOL locally. See the
[Solana faucet cookbook](https://solana.com/developers/cookbook/development/airdrops-and-faucets)
for the full menu.

## License

[MIT](LICENSE)
