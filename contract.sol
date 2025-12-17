// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ERC721A} from "./ERC721A.sol";

interface IEIP4906 {
    event MetadataUpdate(uint256 _tokenId);
    event BatchMetadataUpdate(uint256 _fromTokenId, uint256 _toTokenId);
}

interface IFuglysPermutation {
    function permutedIndexSkipPrefix(
        uint256 tokenId,
        uint256 startTokenId,
        uint256 seed,
        uint256 N,
        uint256 skip
    ) external pure returns (uint256);
}

/* ───────────── Errors ───────────── */
error Auth();
error PausedErr();
error SoldOut();
error WrongValue();
error Closed();
error NotListed();
error CapExceeded();
error TeamPoolCap();
error ZeroAddr();
error AlreadyRevealed();
error BadSeed();
error BadIndex();
error URIQuery();
error TransferFail();
error BadURI();
error EmptyURI();
error ZeroQty();
error BadRoyalty();
error SaleNotEnded();
error NothingToMint();

contract Fuglys is ERC721A, ERC2981, Ownable, IEIP4906 {
    using Strings for uint256;

    /* ───────────── Admin ───────────── */
    address public manager;
    address public treasury;

    /* ───────────── Collection ───────────── */
    uint256 public immutable MAX_SUPPLY;
    uint256 public immutable TEAM_RESERVE;

    /* ───────────── Phases ───────────── */
    bool public phaseTEAM;
    bool public phasePRIVATE;
    bool public phaseWL;
    bool public phasePUB;

    /* ───────────── Prices ───────────── */
    uint256 public priceTEAM;
    uint256 public pricePRIVATE;
    uint256 public priceWL;
    uint256 public pricePUB;

    /* ───────────── Wallet caps ───────────── */
    uint256 public privateWalletCap;
    uint256 public wlWalletCap;
    uint256 public pubWalletCap;

    /* ───────────── Minted per wallet ───────────── */
    mapping(address => uint256) public mintedTEAM;
    mapping(address => uint256) public mintedPRIVATE;
    mapping(address => uint256) public mintedWL;
    mapping(address => uint256) public mintedPUB;

    /* ───────────── Merkle roots ─────────────
       TEAM/PRIVATE/WL leaf: keccak256(abi.encodePacked(addr, maxAllowed))
    */
    bytes32 public merkleRootTEAM;
    bytes32 public merkleRootPRIVATE;
    bytes32 public merkleRootWL;

    /* ───────────── PRIVATE reserved (named) ─────────────
       Reserved leaf: keccak256(abi.encodePacked(addr, imageIndex))
       imageIndex must be in [0 .. privateReservedCount-1]
    */
    uint256 public privateReservedCount;
    bytes32 public merkleRootPRIVATEReserved;

    mapping(uint256 => uint256) private _privateIndexByToken; // tokenId -> imageIndex+1 (0 = not reserved)
    mapping(uint256 => bool) public privateImageClaimed; // imageIndex -> claimed
    uint256 public privateClaimedCount;

    /* ───────────── TEAM pool ───────────── */
    uint256 public teamPoolCap; // optional extra cap; if 0 => TEAM_RESERVE
    uint256 public teamMinted;

    /* ───────────── Reveal ───────────── */
    bool public revealed;
    uint256 public randomSeed;

    /* ───────────── URIs ───────────── */
    string public placeholderURI; // e.g. https://ipfs.fuglys.art/meta/hidden.json
    string public baseURI_; // must end with "/", e.g. https://ipfs.fuglys.art/meta/

    /* ───────────── Royalty ───────────── */
    uint96 public royaltyBps;

    /* ───────────── External permutation ───────────── */
    IFuglysPermutation public perm;

    /* ───────────── Pause / Reentrancy ───────────── */
    bool public paused;
    bool private _locked;

    /* ───────────── Modifiers ───────────── */
    modifier onlyManagerOrOwner() {
        if (msg.sender != owner() && msg.sender != manager) revert Auth();
        _;
    }

    modifier whenNotPaused() {
        if (paused) revert PausedErr();
        _;
    }

    modifier nonReentrant() {
        require(!_locked, "reentrancy");
        _locked = true;
        _;
        _locked = false;
    }

    modifier supplyCheck(uint256 qty) {
        if (_nextTokenId() - _startTokenId() + qty > MAX_SUPPLY)
            revert SoldOut();
        _;
    }

    modifier valueCheck(uint256 need) {
        if (msg.value != need) revert WrongValue();
        _;
    }

    /* ───────────── Constructor ───────────── */
    constructor(
        string memory name_,
        string memory symbol_,
        uint256 maxSupply_,
        uint256 teamReserve_,
        uint256 reservedCount_,
        address admin_,
        address manager_,
        address treasury_,
        address permContract_,
        uint96 royaltyBps_
    ) ERC721A(name_, symbol_) Ownable(admin_) {
        if (
            admin_ == address(0) ||
            manager_ == address(0) ||
            treasury_ == address(0) ||
            permContract_ == address(0)
        ) revert ZeroAddr();

        if (maxSupply_ == 0) revert BadSeed();
        if (reservedCount_ >= maxSupply_) revert BadIndex();
        if (teamReserve_ > maxSupply_) revert BadIndex();
        if (royaltyBps_ > 10_000) revert BadRoyalty();

        MAX_SUPPLY = maxSupply_;
        TEAM_RESERVE = teamReserve_;
        privateReservedCount = reservedCount_;

        manager = manager_;
        treasury = treasury_;
        perm = IFuglysPermutation(permContract_);

        royaltyBps = royaltyBps_;
        _setDefaultRoyalty(treasury_, royaltyBps_);
    }

    /* ───────────── Admin setters ───────────── */
    function setManager(address m) external onlyOwner {
        if (m == address(0)) revert ZeroAddr();
        manager = m;
    }

    function setTreasury(address t) external onlyOwner {
        if (t == address(0)) revert ZeroAddr();
        treasury = t;
        _setDefaultRoyalty(t, royaltyBps);
    }

    function setRoyalty(uint96 newBps) external onlyOwner {
        if (newBps > 10_000) revert BadRoyalty();
        royaltyBps = newBps;
        _setDefaultRoyalty(treasury, newBps);
    }

    function setMerkleRoots(
        bytes32 teamRoot,
        bytes32 privateRoot,
        bytes32 wlRoot,
        bytes32 privateReservedRoot
    ) external onlyManagerOrOwner {
        merkleRootTEAM = teamRoot;
        merkleRootPRIVATE = privateRoot;
        merkleRootWL = wlRoot;
        merkleRootPRIVATEReserved = privateReservedRoot;
    }

    function setPhases(
        bool team_,
        bool private_,
        bool wl_,
        bool pub_
    ) external onlyManagerOrOwner {
        phaseTEAM = team_;
        phasePRIVATE = private_;
        phaseWL = wl_;
        phasePUB = pub_;
    }

    function setPrices(
        uint256 teamP,
        uint256 privateP,
        uint256 wlP,
        uint256 pubP
    ) external onlyManagerOrOwner {
        priceTEAM = teamP;
        pricePRIVATE = privateP;
        priceWL = wlP;
        pricePUB = pubP;
    }

    function setCaps(
        uint256 privateCap,
        uint256 wlCap,
        uint256 pubCap
    ) external onlyManagerOrOwner {
        privateWalletCap = privateCap;
        wlWalletCap = wlCap;
        pubWalletCap = pubCap;
    }

    function setTeamPoolCap(uint256 cap) external onlyManagerOrOwner {
        teamPoolCap = cap;
    }

    function setPlaceholderURI(
        string calldata uri
    ) external onlyManagerOrOwner {
        if (bytes(uri).length == 0) revert EmptyURI();
        placeholderURI = uri;
        emit BatchMetadataUpdate(
            _startTokenId(),
            _startTokenId() + MAX_SUPPLY - 1
        );
    }

    function setBaseURI(string calldata uri) external onlyManagerOrOwner {
        if (bytes(uri).length == 0) revert EmptyURI();
        if (!_endsWithSlash(uri)) revert BadURI();
        baseURI_ = uri;

        if (revealed) {
            emit BatchMetadataUpdate(
                _startTokenId(),
                _startTokenId() + MAX_SUPPLY - 1
            );
        }
    }

    function pause() external onlyManagerOrOwner {
        paused = true;
    }

    function unpause() external onlyManagerOrOwner {
        paused = false;
    }

    /* ───────────── Reveal ───────────── */
    function reveal(uint256 seed) external onlyManagerOrOwner {
        if (revealed) revert AlreadyRevealed();
        if (seed == 0) revert BadSeed();
        if (!_endsWithSlash(baseURI_)) revert BadURI();

        randomSeed = seed;
        revealed = true;

        emit BatchMetadataUpdate(
            _startTokenId(),
            _startTokenId() + MAX_SUPPLY - 1
        );
    }

    /* ───────────── tokenURI ───────────── */
    function tokenURI(
        uint256 tokenId
    ) public view override returns (string memory) {
        if (!_exists(tokenId)) revert URIQuery();
        if (!revealed) return placeholderURI;

        uint256 stored = _privateIndexByToken[tokenId];
        if (stored != 0) {
            return
                string(
                    abi.encodePacked(baseURI_, (stored - 1).toString(), ".json")
                );
        }

        uint256 idx = perm.permutedIndexSkipPrefix(
            tokenId,
            _startTokenId(),
            randomSeed,
            MAX_SUPPLY,
            privateReservedCount
        );

        return string(abi.encodePacked(baseURI_, idx.toString(), ".json"));
    }

    /* ───────────── TEAM allowlist mint ───────────── */
    function mintTEAM(
        uint256 qty,
        uint256 maxAllowed,
        bytes32[] calldata proof
    )
        external
        payable
        whenNotPaused
        supplyCheck(qty)
        valueCheck(priceTEAM * qty)
        nonReentrant
    {
        if (qty == 0) revert ZeroQty();
        if (!phaseTEAM) revert Closed();

        bool ok = MerkleProof.verify(
            proof,
            merkleRootTEAM,
            keccak256(abi.encodePacked(msg.sender, maxAllowed))
        );
        if (!ok) revert NotListed();

        if (mintedTEAM[msg.sender] + qty > maxAllowed) revert CapExceeded();

        uint256 poolCap = teamPoolCap == 0 ? TEAM_RESERVE : teamPoolCap;
        if (teamMinted + qty > poolCap) revert TeamPoolCap();

        mintedTEAM[msg.sender] += qty;
        teamMinted += qty;

        _safeMint(msg.sender, qty);
        _forwardETH();
    }

    /* ───────────── PRIVATE reserved (named) mint ───────────── */
    function claimPRIVATE(
        uint256 imageIndex,
        bytes32[] calldata proof
    )
        external
        payable
        whenNotPaused
        supplyCheck(1)
        valueCheck(pricePRIVATE)
        nonReentrant
    {
        if (!phasePRIVATE) revert Closed();
        if (imageIndex >= privateReservedCount) revert BadIndex();
        if (privateImageClaimed[imageIndex]) revert CapExceeded();

        bool ok = MerkleProof.verify(
            proof,
            merkleRootPRIVATEReserved,
            keccak256(abi.encodePacked(msg.sender, imageIndex))
        );
        if (!ok) revert NotListed();

        uint256 tokenId = _nextTokenId();
        _safeMint(msg.sender, 1);

        _privateIndexByToken[tokenId] = imageIndex + 1;
        privateImageClaimed[imageIndex] = true;
        privateClaimedCount++;

        mintedPRIVATE[msg.sender] += 1;

        _forwardETH();
    }

    /* ───────────── PRIVATE allowlist mint ───────────── */
    function mintPRIVATE(
        uint256 qty,
        uint256 maxAllowed,
        bytes32[] calldata proof
    )
        external
        payable
        whenNotPaused
        supplyCheck(qty)
        valueCheck(pricePRIVATE * qty)
        nonReentrant
    {
        if (qty == 0) revert ZeroQty();
        if (!phasePRIVATE) revert Closed();

        bool ok = MerkleProof.verify(
            proof,
            merkleRootPRIVATE,
            keccak256(abi.encodePacked(msg.sender, maxAllowed))
        );
        if (!ok) revert NotListed();

        uint256 cap = _min(privateWalletCap, maxAllowed);
        if (mintedPRIVATE[msg.sender] + qty > cap) revert CapExceeded();

        mintedPRIVATE[msg.sender] += qty;
        _safeMint(msg.sender, qty);

        _forwardETH();
    }

    /* ───────────── WL allowlist mint ───────────── */
    function mintWL(
        uint256 qty,
        uint256 maxAllowed,
        bytes32[] calldata proof
    )
        external
        payable
        whenNotPaused
        supplyCheck(qty)
        valueCheck(priceWL * qty)
        nonReentrant
    {
        if (qty == 0) revert ZeroQty();
        if (!phaseWL) revert Closed();

        bool ok = MerkleProof.verify(
            proof,
            merkleRootWL,
            keccak256(abi.encodePacked(msg.sender, maxAllowed))
        );
        if (!ok) revert NotListed();

        uint256 cap = _min(wlWalletCap, maxAllowed);
        if (mintedWL[msg.sender] + qty > cap) revert CapExceeded();

        mintedWL[msg.sender] += qty;
        _safeMint(msg.sender, qty);

        _forwardETH();
    }

    /* ───────────── Public mint ───────────── */
    function mintPublic(
        uint256 qty
    )
        external
        payable
        whenNotPaused
        supplyCheck(qty)
        valueCheck(pricePUB * qty)
        nonReentrant
    {
        if (qty == 0) revert ZeroQty();
        if (!phasePUB) revert Closed();

        if (mintedPUB[msg.sender] + qty > pubWalletCap) revert CapExceeded();

        mintedPUB[msg.sender] += qty;
        _safeMint(msg.sender, qty);

        _forwardETH();
    }

    /* ───────────── Finalize: mint remainder to treasury (one tx) ───────────── */
    function mintRemainderToTreasury()
        external
        onlyManagerOrOwner
        nonReentrant
    {
        // Require all sale phases closed
        if (phaseTEAM || phasePRIVATE || phaseWL || phasePUB)
            revert SaleNotEnded();

        uint256 minted = _nextTokenId() - _startTokenId(); // count already minted
        if (minted >= MAX_SUPPLY) revert NothingToMint();

        uint256 qty = MAX_SUPPLY - minted;

        // Batch mint (ERC721A) in one transaction
        _safeMint(treasury, qty);
    }

    /* ───────────── Helpers ───────────── */
    function _forwardETH() internal {
        if (msg.value == 0) return;
        (bool ok, ) = treasury.call{value: msg.value}("");
        if (!ok) revert TransferFail();
    }

    function _startTokenId() internal pure override returns (uint256) {
        return 1;
    }

    function _endsWithSlash(string memory s) internal pure returns (bool) {
        bytes memory b = bytes(s);
        return b.length > 0 && b[b.length - 1] == bytes1("/");
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function supportsInterface(
        bytes4 interfaceId
    ) public view override(ERC721A, ERC2981) returns (bool) {
        return
            ERC721A.supportsInterface(interfaceId) ||
            ERC2981.supportsInterface(interfaceId);
    }

    receive() external payable {}

    fallback() external payable {}
}
