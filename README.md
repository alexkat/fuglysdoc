# Fuglys NFT Smart Contract

`Fuglys` is an advanced ERC-721A NFT smart contract with multi-phase minting, Merkle-based allowlists, private named reservations, delayed reveal with deterministic permutation, and EIP-2981 royalties.

The contract is designed for fair distribution, gas efficiency, and full control over mint phases and metadata reveal.

---

## Features

- ERC721A — gas-efficient batch minting  
- Multi-phase minting:
  - TEAM  
  - PRIVATE (allowlist)  
  - PRIVATE Reserved (named images)  
  - WL (whitelist)  
  - Public  
- Merkle tree allowlists with per-wallet caps  
- Private reserved NFTs with fixed metadata indices  
- Delayed reveal using placeholder metadata  
- Deterministic permutation after reveal  
- External permutation contract  
- EIP-2981 royalties  
- Pause / unpause mechanism  
- Manager + Owner roles  
- EIP-4906 metadata update events  

---

## Contract Overview

- **Contract:** Fuglys  
- **Standard:** ERC721A + ERC2981  
- **Token ID start:** 1  
- **Max supply:** Immutable  

### Roles

| Role | Description |
|-----|------------|
| Owner | Full control, can change manager |
| Manager | Operational control (phases, prices, roots, reveal) |
| Treasury | Receives mint funds & royalties |

---

## Supply & Reservation

| Variable | Description |
|--------|-------------|
| MAX_SUPPLY | Total collection size |
| TEAM_RESERVE | Reserved supply for team |
| privateReservedCount | Number of fixed-index reserved NFTs |

Private reserved NFTs are excluded from permutation and assigned explicitly.

---

## Minting Phases

Each phase can be enabled or disabled independently.

### TEAM Mint

- Merkle allowlist
- Per-wallet cap from Merkle leaf
- Optional TEAM pool cap
- Price: `priceTEAM`

```solidity
mintTEAM(uint256 qty, uint256 maxAllowed, bytes32[] proof)
```

---

### PRIVATE Reserved (Named Images)

- Claim a specific image index
- One NFT per claim
- Fixed metadata index
- Verified via separate Merkle root

```solidity
claimPRIVATE(uint256 imageIndex, bytes32[] proof)
```

Merkle leaf:
```
keccak256(abi.encodePacked(wallet, imageIndex))
```

---

### PRIVATE Allowlist Mint

- Merkle allowlist
- Wallet cap = min(global cap, Merkle cap
- Price: `pricePRIVATE`

```solidity
mintPRIVATE(uint256 qty, uint256 maxAllowed, bytes32[] proof)
```

---

### WL Mint

- Merkle allowlist
- Wallet cap = min(global cap, Merkle cap
- Price: `priceWL`

```solidity
mintWL(uint256 qty, uint256 maxAllowed, bytes32[] proof)
```

---

### Public Mint

- No allowlist
- Wallet cap enforced
- Price: `pricePUB`

```solidity
mintPublic(uint256 qty)
```

---

## Reveal Mechanism

Before reveal:
- All tokens return `placeholderURI`

After reveal:
- Metadata resolved via deterministic permutation
- Reserved tokens bypass permutation

```solidity
reveal(uint256 seed)
```

---

## Metadata Rules

### Before Reveal
```
placeholderURI
```

### After Reveal
```
baseURI/{index}.json
```

- `baseURI` must end with `/`
- Reserved tokens use fixed index
- Non-reserved tokens use permuted index

---

## Royalties (EIP-2981)

- Configurable in basis points
- Max: 10000 (100%)
- Paid to treasury

```solidity
setRoyalty(uint96 newBps)
```

---

## Security Features

- Custom Solidity errors
- Reentrancy protection
- Strict ETH value checks
- Pausable contract
- Supply overflow protection

---

## Events

Supports EIP-4906:

- MetadataUpdate(tokenId)
- BatchMetadataUpdate(fromTokenId, toTokenId)

---

## License

MIT

---

## Deployment Notes

- Deploy permutation contract first
- Base URI must be set before reveal
- Reveal is one-time and irreversible
- Treasury should be a multisig wallet
