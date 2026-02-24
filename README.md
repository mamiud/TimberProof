# TimberProof

TimberProof is a Clarity smart contract deployed on the Stacks blockchain that mints SIP-009 NFT certificates for timber batches. Each certificate anchors on-chain origin verification and sustainable forestry compliance data, providing an immutable, auditable trail from forest to market.

---

## Features

- **SIP-009 compliant NFTs** — each timber batch is represented as a transferable, uniquely identified NFT
- **On-chain provenance** — origin country, forest region, species, harvest year, and volume are stored directly on-chain
- **Certification workflow** — accredited auditors can certify, suspend, or lift suspensions on any batch
- **Permanent revocation** — the contract owner can irrevocably revoke a certificate
- **IPFS documentation anchoring** — each NFT stores a content-addressed CID linking to supporting legal and forestry documents
- **Auditor registry** — the owner manages a permissioned set of accredited third-party auditors
- **Emergency pause** — the contract owner can halt all state-changing operations
- **Flexible metadata** — a global base URI and per-token URI overrides support both static and dynamic metadata hosting

---

## Contract Architecture

### Compliance Status Codes

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-PENDING` | `0` | Minted, awaiting auditor review |
| `STATUS-CERTIFIED` | `1` | Verified by an accredited auditor |
| `STATUS-SUSPENDED` | `2` | Temporarily flagged; not transferable |
| `STATUS-REVOKED` | `3` | Permanently invalidated |

### Error Codes

| Constant | Code | Trigger |
|---|---|---|
| `ERR-NOT-OWNER` | `u100` | Caller is not the contract owner |
| `ERR-NOT-AUTHORIZED` | `u101` | Caller lacks required role |
| `ERR-TOKEN-NOT-FOUND` | `u102` | Token ID does not exist |
| `ERR-ALREADY-EXISTS` | `u103` | Resource already registered |
| `ERR-INVALID-PARAMS` | `u104` | One or more parameters failed validation |
| `ERR-TRANSFER-FAILED` | `u105` | NFT transfer failed |
| `ERR-AUDITOR-EXISTS` | `u106` | Auditor is already registered |
| `ERR-AUDITOR-NOT-FOUND` | `u107` | Auditor is not registered |
| `ERR-BATCH-SUSPENDED` | `u108` | Batch is already suspended or revoked |
| `ERR-ALREADY-CERTIFIED` | `u109` | Batch is not in PENDING status |
| `ERR-NOT-SUSPENDED` | `u110` | Batch is not currently suspended |

---

## Contract Functions

### Auditor Management

#### `add-auditor`
**Access:** Contract owner only

| Parameter | Type | Description |
|---|---|---|
| `auditor` | `principal` | Address of the auditor to register |
| `name` | `string-ascii 64` | Human-readable name of the auditing body |

Registers a new accredited auditor. Reverts if the address is already in the registry or the name is empty.

---

#### `revoke-auditor`
**Access:** Contract owner only

| Parameter | Type | Description |
|---|---|---|
| `auditor` | `principal` | Address of the auditor to de-accredit |

Sets the auditor's `accredited` flag to `false`, preventing them from performing future certifications or suspensions. The registry entry is retained for historical reference.

---

### Minting

#### `mint-timber-certificate`
**Access:** Any principal (producer or forester)

| Parameter | Type | Description |
|---|---|---|
| `origin-country` | `string-ascii 64` | Country where timber was harvested |
| `forest-region` | `string-ascii 128` | Forest region or concession identifier |
| `species` | `string-ascii 64` | Tree species common name |
| `volume-m3` | `uint` | Volume in cubic metres, scaled by 100 (e.g., `1050` = 10.50 m³) |
| `harvest-year` | `uint` | Year of harvest; must be >= 1900 |
| `certification-std` | `string-ascii 32` | Certification standard (e.g., `"FSC"`, `"PEFC"`, `"SFI"`) |
| `cert-reference` | `string-ascii 64` | External certification reference number |
| `ipfs-doc-hash` | `string-ascii 128` | IPFS CID of supporting documentation package |

Mints a new `timber-certificate` NFT to the caller, stores all batch metadata on-chain, and sets the initial status to `STATUS-PENDING`. Returns the new token ID. Reverts if the contract is paused or any parameter fails validation.

---

### Certification

#### `certify-batch`
**Access:** Accredited auditors only

| Parameter | Type | Description |
|---|---|---|
| `token-id` | `uint` | ID of the timber certificate to certify |
| `notes` | `string-ascii 256` | Auditor notes recorded with the certification event |

Transitions the batch from `STATUS-PENDING` to `STATUS-CERTIFIED` and writes a timestamped certification record. Reverts if the batch is not in PENDING status.

---

### Suspension

#### `suspend-batch`
**Access:** Accredited auditors or contract owner

| Parameter | Type | Description |
|---|---|---|
| `token-id` | `uint` | ID of the certificate to suspend |
| `reason` | `string-ascii 256` | Reason for suspension |

Transitions the batch to `STATUS-SUSPENDED` and records the suspension event. Revoked and already-suspended batches cannot be suspended again.

---

#### `lift-suspension`
**Access:** Accredited auditors or contract owner

| Parameter | Type | Description |
|---|---|---|
| `token-id` | `uint` | ID of the suspended certificate |

Returns the batch to `STATUS-PENDING` for re-evaluation. Reverts if the batch is not currently suspended.

---

### Revocation

#### `revoke-certificate`
**Access:** Contract owner only

| Parameter | Type | Description |
|---|---|---|
| `token-id` | `uint` | ID of the certificate to permanently revoke |

Permanently sets the batch status to `STATUS-REVOKED`. This action is irreversible. The NFT remains in the owner's wallet but cannot be transferred or re-certified.

---

### Documentation Update

#### `update-ipfs-hash`
**Access:** Current NFT owner only

| Parameter | Type | Description |
|---|---|---|
| `token-id` | `uint` | ID of the certificate to update |
| `new-hash` | `string-ascii 128` | Replacement IPFS CID |

Allows the token owner to update the linked IPFS documentation hash. Cannot be called on a revoked certificate.

---

### SIP-009 Interface

#### `transfer`
**Access:** Token sender (must equal `tx-sender`)

| Parameter | Type | Description |
|---|---|---|
| `token-id` | `uint` | ID of the certificate to transfer |
| `sender` | `principal` | Current owner address |
| `recipient` | `principal` | Recipient address |

Transfers the NFT between principals. Reverts if the contract is paused, the token is revoked, or the caller does not match the sender.

---

#### `get-last-token-id`
Returns the highest minted token ID as `(ok uint)`.

#### `get-token-uri`
Returns the metadata URI for a given token ID. Uses a per-token override if set; otherwise concatenates `base-uri` with the token ID and `.json`.

#### `get-owner`
Returns the current owner principal for a given token ID.

---

### Read-Only Queries

| Function | Parameters | Returns |
|---|---|---|
| `get-batch-data` | `token-id uint` | Full timber batch map entry or `none` |
| `get-certification` | `token-id uint` | Certification record or `none` |
| `get-suspension` | `token-id uint` | Suspension record or `none` |
| `get-auditor-info` | `auditor principal` | Auditor registry entry or `none` |
| `is-batch-certified` | `token-id uint` | `true` if status is `STATUS-CERTIFIED` |
| `get-batch-status` | `token-id uint` | Status code as `(ok uint)` or error |
| `get-contract-info` | — | Owner, last token ID, base URI, paused state |

---

### Admin Controls

#### `set-base-uri`
**Access:** Contract owner only

| Parameter | Type | Description |
|---|---|---|
| `new-uri` | `string-ascii 128` | New base URI for token metadata |

Updates the global base URI used to construct token metadata URLs.

---

#### `set-token-uri-override`
**Access:** Contract owner only

| Parameter | Type | Description |
|---|---|---|
| `token-id` | `uint` | Token to override |
| `uri` | `string-ascii 256` | Full URI to use for this token |

Sets a per-token metadata URI that takes precedence over the base URI pattern.

---

#### `pause-contract`
**Access:** Contract owner only

Halts all state-changing public functions except admin controls. Emits a `contract-paused` event.

---

#### `unpause-contract`
**Access:** Contract owner only

Resumes normal contract operation. Emits a `contract-unpaused` event.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) >= 2.0
- [Node.js](https://nodejs.org) >= 18 (optional, for testing scripts)
- [Stacks CLI](https://docs.stacks.co/docs/cli) (for mainnet/testnet deployment)

### Setup

1. Clone the repository:

```bash
git clone https://github.com/your-org/timberproof.git
cd timberproof
```

2. Install Clarinet (macOS/Linux via Homebrew):

```bash
brew install clarinet
```

Or download the latest binary from the [Clarinet releases page](https://github.com/hirosystems/clarinet/releases).

3. Verify the installation:

```bash
clarinet --version
```

4. Check contract syntax:

```bash
clarinet check
```

5. Run the test suite:

```bash
clarinet test
```

6. Open an interactive REPL against the contract:

```bash
clarinet console
```

---

## Deployment

### Testnet

1. Configure your deployer wallet in `settings/Testnet.toml` with a funded STX address.

2. Deploy using the Clarinet deployment engine:

```bash
clarinet deployments apply --testnet
```

3. Alternatively, deploy via the Stacks CLI:

```bash
stx deploy_contract timberproof.clar timberproof 2000 0 <private-key> -t
```

### Mainnet

1. Ensure the deployer address holds sufficient STX for transaction fees.

2. Update `settings/Mainnet.toml` with your mainnet deployer address.

3. Deploy:

```bash
clarinet deployments apply --mainnet
```

4. Verify the contract on the [Stacks Explorer](https://explorer.hiro.so) by searching for your deployer address.

### Post-Deployment Configuration

After deployment, execute the following transactions as the contract owner to initialise the system:

1. Register at least one accredited auditor:

```clarity
(contract-call? .timberproof add-auditor 'SP... "Forestry Audit Body Name")
```

2. Confirm the base URI is correct for your metadata hosting:

```clarity
(contract-call? .timberproof set-base-uri "https://your-metadata-host.io/metadata/")
```

3. Verify contract state:

```clarity
(contract-call? .timberproof get-contract-info)
```

---

## License

MIT