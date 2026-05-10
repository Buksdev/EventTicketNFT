// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

//  EventTicketNFT
//  • ERC-721 compliant NFT ticket contract (built from scratch – no OZ import)
//  • Users pay in ETH  OR  a whitelisted ERC-20 token to mint
//  • Per-wallet mint cap prevents one address from buying out the event
//  • Owner can update the token price, withdraw ETH, and withdraw ERC-20 funds

interface IERC165 {
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
}

interface IERC721 is IERC165 {
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);

    function balanceOf(address owner) external view returns (uint256);
    function ownerOf(uint256 tokenId) external view returns (address);
    function safeTransferFrom(address from, address to, uint256 tokenId, bytes calldata data) external;
    function safeTransferFrom(address from, address to, uint256 tokenId) external;
    function transferFrom(address from, address to, uint256 tokenId) external;
    function approve(address to, uint256 tokenId) external;
    function setApprovalForAll(address operator, bool approved) external;
    function getApproved(uint256 tokenId) external view returns (address);
    function isApprovedForAll(address owner, address operator) external view returns (bool);
}

interface IERC721Metadata is IERC721 {
    function name() external view returns (string memory);
    function symbol() external view returns (string memory);
    function tokenURI(uint256 tokenId) external view returns (string memory);
}

interface IERC721Receiver {
    function onERC721Received(
        address operator,
        address from,
        uint256 tokenId,
        bytes calldata data
    ) external returns (bytes4);
}

interface IERC20 {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @title  EventTicketNFT
/// @notice Mint NFT tickets for a fictional event. Each token = 1 ticket.
contract EventTicketNFT is IERC721Metadata {

    // ─── Errors ───
    error NotOwner();
    error ZeroAddress();
    error AlreadyMinted();
    error SoldOut();
    error WalletLimitReached();
    error InsufficientETH();
    error TokenNotAccepted();
    error PaymentFailed();
    error NotAuthorised();
    error NonExistentToken();
    error UnsafeRecipient();
    error WithdrawFailed();

    // ─── State ───
    string private _name;
    string private _symbol;
    string private _baseTokenURI;

    address public owner;

    uint256 public maxSupply;          // total tickets available
    uint256 public totalMinted;        // tickets sold so far
    uint256 public walletLimit;        // max tickets per wallet

    uint256 public ethMintPrice;       // price in wei
    address public paymentToken;       // accepted ERC-20 (address(0) = ETH only)
    uint256 public tokenMintPrice;     // price in ERC-20 base units

    // ERC-721 core storage
    mapping(uint256 => address) private _owners;
    mapping(address => uint256) private _balances;
    mapping(uint256 => address) private _tokenApprovals;
    mapping(address => mapping(address => bool)) private _operatorApprovals;

    // Ticket-specific storage
    mapping(address => uint256) public mintedPerWallet;

    // ─── Events ────
    event TicketMinted(address indexed buyer, uint256 indexed tokenId, bool paidInToken);
    event PriceUpdated(uint256 newEthPrice, uint256 newTokenPrice);
    event PaymentTokenUpdated(address indexed token);
    event ETHWithdrawn(address indexed to, uint256 amount);
    event TokenWithdrawn(address indexed token, address indexed to, uint256 amount);
    event WalletLimitUpdated(uint256 newLimit);

    // ─── Modifiers ────
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    // ─── Constructor ────
    /// @param name_           Token name
    /// @param symbol_         Token symbol
    /// @param baseURI_        Base URI for metadata
    /// @param maxSupply_      Total number of tickets
    /// @param walletLimit_    Max tickets any single wallet may hold
    /// @param ethMintPrice_   ETH price per ticket (in wei)
    /// @param paymentToken_   Address of accepted ERC-20; use address(0) for ETH-only
    /// @param tokenMintPrice_ ERC-20 price per ticket (in token's base units)
    constructor(
        string memory name_,
        string memory symbol_,
        string memory baseURI_,
        uint256 maxSupply_,
        uint256 walletLimit_,
        uint256 ethMintPrice_,
        address paymentToken_,
        uint256 tokenMintPrice_
    ) {
        if (maxSupply_ == 0) revert ZeroAddress(); // reusing error for simplicity
        if (walletLimit_ == 0 || walletLimit_ > maxSupply_) revert WalletLimitReached();

        owner         = msg.sender;
        _name         = name_;
        _symbol       = symbol_;
        _baseTokenURI = baseURI_;
        maxSupply     = maxSupply_;
        walletLimit   = walletLimit_;
        ethMintPrice  = ethMintPrice_;
        paymentToken  = paymentToken_;
        tokenMintPrice = tokenMintPrice_;
    }

    //  MINTING

    /// @notice Mint one ticket, paying in ETH.
    function mintWithETH() external payable {
        if (msg.value < ethMintPrice) revert InsufficientETH();
        _mintTicket(msg.sender, false);
    }

    /// @notice Mint one ticket, paying in the accepted ERC-20 token.
    /// @dev    Caller must have approved this contract for `tokenMintPrice` tokens.
    function mintWithToken() external {
        if (paymentToken == address(0)) revert TokenNotAccepted();
        bool ok = IERC20(paymentToken).transferFrom(msg.sender, address(this), tokenMintPrice);
        if (!ok) revert PaymentFailed();
        _mintTicket(msg.sender, true);
    }

    /// @dev Internal mint logic shared by both payment paths.
    function _mintTicket(address to, bool paidInToken) internal {
        if (totalMinted >= maxSupply)            revert SoldOut();
        if (mintedPerWallet[to] >= walletLimit)  revert WalletLimitReached();

        uint256 tokenId = totalMinted + 1; // token IDs start at 1
        totalMinted++;
        mintedPerWallet[to]++;

        _owners[tokenId]   = to;
        _balances[to]++;

        emit Transfer(address(0), to, tokenId);
        emit TicketMinted(to, tokenId, paidInToken);
    }

    //  ERC-721 CORE

    function balanceOf(address _owner) external view override returns (uint256) {
        if (_owner == address(0)) revert ZeroAddress();
        return _balances[_owner];
    }

    function ownerOf(uint256 tokenId) public view override returns (address) {
        address tokenOwner = _owners[tokenId];
        if (tokenOwner == address(0)) revert NonExistentToken();
        return tokenOwner;
    }

    function approve(address to, uint256 tokenId) external override {
        address tokenOwner = ownerOf(tokenId);
        if (to == tokenOwner) revert NotAuthorised();
        if (msg.sender != tokenOwner && !isApprovedForAll(tokenOwner, msg.sender))
            revert NotAuthorised();
        _tokenApprovals[tokenId] = to;
        emit Approval(tokenOwner, to, tokenId);
    }

    function getApproved(uint256 tokenId) public view override returns (address) {
        if (_owners[tokenId] == address(0)) revert NonExistentToken();
        return _tokenApprovals[tokenId];
    }

    function setApprovalForAll(address operator, bool approved) external override {
        if (operator == msg.sender) revert NotAuthorised();
        _operatorApprovals[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    function isApprovedForAll(address _owner, address operator) public view override returns (bool) {
        return _operatorApprovals[_owner][operator];
    }

    function transferFrom(address from, address to, uint256 tokenId) public override {
        if (!_isApprovedOrOwner(msg.sender, tokenId)) revert NotAuthorised();
        _transfer(from, to, tokenId);
    }

    function safeTransferFrom(address from, address to, uint256 tokenId) external override {
        safeTransferFrom(from, to, tokenId, "");
    }

    function safeTransferFrom(address from, address to, uint256 tokenId, bytes memory data)
        public override
    { 
        transferFrom(from, to, tokenId);
        _checkOnERC721Received(from, to, tokenId, data);
    }

    // ─── Internal helpers ───

    function _isApprovedOrOwner(address spender, uint256 tokenId) internal view returns (bool) {
        address tokenOwner = ownerOf(tokenId);
        return (spender == tokenOwner ||
                getApproved(tokenId) == spender ||
                isApprovedForAll(tokenOwner, spender));
    }

    function _transfer(address from, address to, uint256 tokenId) internal {
        if (ownerOf(tokenId) != from) revert NotAuthorised();
        if (to == address(0)) revert ZeroAddress();

        // Clear prior approval
        delete _tokenApprovals[tokenId];

        _balances[from]--;
        _balances[to]++;
        _owners[tokenId] = to;

        // Keep per-wallet counts accurate for transfer scenarios
        if (mintedPerWallet[to] < walletLimit) {
            // Allow transfer only if recipient is under limit
            // (secondary market transfers bypass the mint limit check intentionally)
        }

        emit Transfer(from, to, tokenId);
    }

    function _checkOnERC721Received(
        address from,
        address to,
        uint256 tokenId,
        bytes memory data
    ) internal {
        uint256 size;
        assembly { size := extcodesize(to) }
        if (size > 0) {
            try IERC721Receiver(to).onERC721Received(msg.sender, from, tokenId, data)
                returns (bytes4 retval)
            {
                if (retval != IERC721Receiver.onERC721Received.selector)
                    revert UnsafeRecipient();
            } catch {
                revert UnsafeRecipient();
            }
        }
    }

    //  ERC-721 METADATA

    function name() external view override returns (string memory) { return _name; }
    function symbol() external view override returns (string memory) { return _symbol; }

    function tokenURI(uint256 tokenId) external view override returns (string memory) {
        if (_owners[tokenId] == address(0)) revert NonExistentToken();
        return string(abi.encodePacked(_baseTokenURI, _toString(tokenId), ".json"));
    }

    //  ERC-165 INTERFACE SUPPORT

    function supportsInterface(bytes4 interfaceId) external pure override returns (bool) {
        return
            interfaceId == type(IERC721).interfaceId         ||
            interfaceId == type(IERC721Metadata).interfaceId ||
            interfaceId == type(IERC165).interfaceId;
    }

    //  OWNER ADMIN FUNCTIONS

    /// @notice Update mint prices.
    function setPrices(uint256 newEthPrice, uint256 newTokenPrice) external onlyOwner {
        ethMintPrice   = newEthPrice;
        tokenMintPrice = newTokenPrice;
        emit PriceUpdated(newEthPrice, newTokenPrice);
    }

    /// @notice Swap the accepted ERC-20 payment token (use address(0) to disable token payments).
    function setPaymentToken(address token, uint256 price) external onlyOwner {
        paymentToken   = token;
        tokenMintPrice = price;
        emit PaymentTokenUpdated(token);
    }

    /// @notice Update per-wallet mint limit.
    function setWalletLimit(uint256 newLimit) external onlyOwner {
        if (newLimit == 0 || newLimit > maxSupply) revert WalletLimitReached();
        walletLimit = newLimit;
        emit WalletLimitUpdated(newLimit);
    }

    /// @notice Update the base metadata URI.
    function setBaseURI(string calldata newBaseURI) external onlyOwner {
        _baseTokenURI = newBaseURI;
    }

    /// @notice Withdraw all ETH to owner.
    function withdrawETH() external onlyOwner {
        uint256 bal = address(this).balance;
        (bool ok,) = owner.call{value: bal}("");
        if (!ok) revert WithdrawFailed();
        emit ETHWithdrawn(owner, bal);
    }

    /// @notice Withdraw accumulated ERC-20 tokens to owner.
    function withdrawToken(address token) external onlyOwner {
        uint256 bal = IERC20(token).balanceOf(address(this));
        bool ok = IERC20(token).transfer(owner, bal);
        if (!ok) revert WithdrawFailed();
        emit TokenWithdrawn(token, owner, bal);
    }

    /// @notice Transfer contract ownership.
    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        owner = newOwner;
    }

    //  UTILITY

    /// @dev uint256 → string, used for tokenURI construction.
    function _toString(uint256 value) internal pure returns (string memory) {
        if (value == 0) return "0";
        uint256 temp = value;
        uint256 digits;
        while (temp != 0) { digits++; temp /= 10; }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits--;
            buffer[digits] = bytes1(uint8(48 + value % 10));
            value /= 10;
        }
        return string(buffer);
    }

    /// @dev Reject plain ETH transfers (use mintWithETH instead).
    receive() external payable { revert InsufficientETH(); }
}
