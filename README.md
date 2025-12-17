# Fuglys NFT Smart Contract

`Fuglys` is an advanced ERC-721A NFT smart contract with multi-phase minting, Merkle-based allowlists, private named reservations, delayed reveal with deterministic permutation, and EIP-2981 royalties.

The contract is designed for **fair distribution**, **gas efficiency**, and **full administrative control** over mint phases, pricing, allowlists, and metadata reveal.

---

## Features

- **ERC721A** — gas-efficient batch minting  
- **Multi-phase minting**:
  - TEAM  
  - PRIVATE (allowlist)  
  - PRIVATE Reserved (named / 1-of-1 images)  
  - WL (whitelist)  
  - Public  
- **Merkle tree allowlists** with per-wallet caps  
- **Private reserved NFTs** with fixed metadata indices  
- **Delayed reveal** using placeholder metadata  
- **Deterministic permutation** after reveal  
- **External permutation contract**  
- **EIP-2981 royalties**  
- **Pause / unpause** mechanism  
- **Owner + Manager** roles  
- **EIP-4906 metadata update events**  
- **Finalization function** to mint all remaining NFTs to treasury in one transaction

---

## Contract Overview

- **Contract name:** Fuglys  
- **Token standard:** ERC721A + ERC2981  
- **Token ID start:** `1`  
- **Max supply:** Immutable (`MAX_SUPPLY`)  

---

## Roles

| Role | Description |
|----|------------|
| **Owner** | Full control, can change manager and critical parameters |
| **Manager** | Operational control (phases, prices, roots, reveal) |
| **Treasury** | Receives mint funds and royalties |

---

## Supply & Reservation

| Variable | Description |
|--------|-------------|
| `MAX_SUPPLY` | Total collection size |
| `TEAM_RESERVE` | Reserved supply for TEAM mint |
| `privateReservedCount` | Number of fixed-index private reserved NFTs |

**Private reserved NFTs** are excluded from permutation and always resolve to their predefined metadata index.

---

## Minting Phases

Each phase can be enabled or disabled independently.

---

### TEAM Mint

- Merkle allowlist  
- Per-wallet cap from Merkle leaf  
- Optional TEAM pool cap  
- Price: `priceTEAM`  

```solidity
mintTEAM(uint256 qty, uint256 maxAllowed, bytes32[] calldata proof)
```

Merkle leaf:
```
keccak256(abi.encodePacked(wallet, maxAllowed))
```

---

### PRIVATE Reserved (Named / 1-of-1)

- Claim a **specific image index**
- One NFT per claim
- Fixed metadata index
- Verified via separate Merkle root

```solidity
claimPRIVATE(uint256 imageIndex, bytes32[] calldata proof)
```

Merkle leaf:
```
keccak256(abi.encodePacked(wallet, imageIndex))
```

---

### PRIVATE Allowlist Mint

- Merkle allowlist  
- Wallet cap = `min(privateWalletCap, maxAllowed)`  
- Price: `pricePRIVATE`  

```solidity
mintPRIVATE(uint256 qty, uint256 maxAllowed, bytes32[] calldata proof)
```

---

### WL Mint

- Merkle allowlist  
- Wallet cap = `min(wlWalletCap, maxAllowed)`  
- Price: `priceWL`  

```solidity
mintWL(uint256 qty, uint256 maxAllowed, bytes32[] calldata proof)
```

---

### Public Mint

- No allowlist  
- Wallet cap enforced (`pubWalletCap`)  
- Price: `pricePUB`  

```solidity
mintPublic(uint256 qty)
```

---

## Reveal Mechanism

### Before Reveal
- All tokens return `placeholderURI`

### After Reveal
- Metadata resolved via deterministic permutation
- Reserved tokens bypass permutation

```solidity
reveal(uint256 seed)
```

**Rules:**
- `baseURI` must end with `/`
- Reveal can be executed **only once**
- Reveal is **irreversible**

---

## Metadata Resolution

### Before Reveal
```
placeholderURI
```

### After Reveal
```
baseURI/{index}.json
```

- Reserved tokens use fixed index  
- Non-reserved tokens use permuted index  
- Permutation skips reserved prefix  

---

## Finalization: Mint Remaining Supply to Treasury

After **all sale phases are closed**, the contract owner or manager can mint **all remaining, unminted NFTs** to the treasury **in a single transaction**.

```solidity
mintRemainderToTreasury()
```

### Behavior
- Reverts if any sale phase is still active  
- Calculates remaining supply automatically  
- Mints remaining NFTs directly to `treasury`  
- Can be executed **only once**  

### Purpose
- Finalize total supply
- Allocate unsold NFTs to treasury
- Prevent any further public minting

---

## Royalties (EIP-2981)

- Configurable in basis points (bps)  
- Maximum: `10000` (100%)  
- Paid directly to `treasury`  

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
- Phase-gated minting  
- Admin-only finalization  

---

## Events

Supports **EIP-4906**:

- `MetadataUpdate(uint256 tokenId)`  
- `BatchMetadataUpdate(uint256 fromTokenId, uint256 toTokenId)`  

---

## Deployment Notes

- Deploy permutation contract first  
- Set Merkle roots before opening phases  
- Set `baseURI` before calling `reveal()`  
- Reveal is one-time and irreversible  
- Treasury **should be a multisig wallet**  
- Call `mintRemainderToTreasury()` only after sales end  

---

## License

MIT
