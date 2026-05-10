// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console} from "forge-std/Test.sol";
import {EventTicketNFT} from "../src/EventTicketNFT.sol";
import {MockERC20} from "../src/MockERC20.sol";

/// @title  EventTicketNFT – Full Test Suite
/// @notice Covers:
///   • Deployment & initial state
///   • Minting with ETH (happy path + all failure cases)
///   • Minting with ERC-20 (happy path + all failure cases)
///   • Per-wallet limit enforcement
///   • Sell-out protection
///   • ERC-721 transfers, approvals, safeTransferFrom
///   • Admin functions (price changes, withdrawals, ownership transfer)
///   • tokenURI construction
///   • ERC-165 interface support
contract EventTicketNFTTest is Test {

    // ── Fixtures ───
    EventTicketNFT public nft;
    MockERC20      public token;

    address public deployer  = address(0xDEAD);
    address public alice     = address(0xA11CE);
    address public bob       = address(0xB0B);
    address public carol     = address(0xCA501);
    address public mallory   = address(0xBAD);   // attacker

    uint256 constant MAX_SUPPLY   = 10;
    uint256 constant WALLET_LIMIT = 3;
    uint256 constant ETH_PRICE    = 0.01 ether;
    uint256 constant TOKEN_PRICE  = 5_000_000;  // 5 mUSDC

    string constant BASE_URI = "ipfs://Qm.../";

    // ── Setup ──
    function setUp() public {
        token = new MockERC20();

        vm.prank(deployer);
        nft = new EventTicketNFT(
            "SolanaBreaker Fest 2025",
            "SBFEST",
            BASE_URI,
            MAX_SUPPLY,
            WALLET_LIMIT,
            ETH_PRICE,
            address(token),
            TOKEN_PRICE
        );

        // Fund test wallets with ETH
        vm.deal(alice,   10 ether);
        vm.deal(bob,     10 ether);
        vm.deal(carol,   10 ether);
        vm.deal(mallory, 10 ether);

        // Mint ERC-20 tokens to alice and bob
        token.mint(alice, 100 * TOKEN_PRICE);
        token.mint(bob,   100 * TOKEN_PRICE);
    }

    //  1. DEPLOYMENT

    function test_InitialState() public view {
        assertEq(nft.name(),         "SolanaBreaker Fest 2025");
        assertEq(nft.symbol(),       "SBFEST");
        assertEq(nft.owner(),        deployer);
        assertEq(nft.maxSupply(),    MAX_SUPPLY);
        assertEq(nft.totalMinted(),  0);
        assertEq(nft.walletLimit(),  WALLET_LIMIT);
        assertEq(nft.ethMintPrice(), ETH_PRICE);
        assertEq(nft.paymentToken(), address(token));
        assertEq(nft.tokenMintPrice(), TOKEN_PRICE);
    }

    function test_SupportsRequiredInterfaces() public view {
        // ERC-165
        assertTrue(nft.supportsInterface(0x01ffc9a7));
        // ERC-721
        assertTrue(nft.supportsInterface(0x80ac58cd));
        // ERC-721 Metadata
        assertTrue(nft.supportsInterface(0x5b5e139f));
        // Random interface – must be false
        assertFalse(nft.supportsInterface(0xdeadbeef));
    }

    //  2. MINTING WITH ETH

    function test_MintWithETH_HappyPath() public {
        vm.prank(alice);
        nft.mintWithETH{value: ETH_PRICE}();

        assertEq(nft.totalMinted(),      1);
        assertEq(nft.ownerOf(1),         alice);
        assertEq(nft.balanceOf(alice),   1);
        assertEq(nft.mintedPerWallet(alice), 1);
    }

    function test_MintWithETH_EmitsTransferEvent() public {
        vm.expectEmit(true, true, true, true);
        emit Transfer(address(0), alice, 1);

        vm.prank(alice);
        nft.mintWithETH{value: ETH_PRICE}();
    }

    function test_MintWithETH_EmitsTicketMintedEvent() public {
        vm.expectEmit(true, true, false, true);
        emit TicketMinted(alice, 1, false);

        vm.prank(alice);
        nft.mintWithETH{value: ETH_PRICE}();
    }

    function test_MintWithETH_Revert_InsufficientETH() public {
        vm.prank(alice);
        vm.expectRevert(EventTicketNFT.InsufficientETH.selector);
        nft.mintWithETH{value: ETH_PRICE - 1}();
    }

    function test_MintWithETH_AcceptsOverpayment() public {
        // Contract keeps any ETH sent above the price
        vm.prank(alice);
        nft.mintWithETH{value: ETH_PRICE * 2}();
        assertEq(nft.ownerOf(1), alice);
        assertEq(address(nft).balance, ETH_PRICE * 2);
    }

    function test_MintMultiple_UpToWalletLimit() public {
        vm.startPrank(alice);
        for (uint256 i = 0; i < WALLET_LIMIT; i++) {
            nft.mintWithETH{value: ETH_PRICE}();
        }
        vm.stopPrank();

        assertEq(nft.balanceOf(alice),       WALLET_LIMIT);
        assertEq(nft.mintedPerWallet(alice),  WALLET_LIMIT);
    }

    function test_MintWithETH_Revert_WalletLimitReached() public {
        vm.startPrank(alice);
        for (uint256 i = 0; i < WALLET_LIMIT; i++) {
            nft.mintWithETH{value: ETH_PRICE}();
        }
        vm.expectRevert(EventTicketNFT.WalletLimitReached.selector);
        nft.mintWithETH{value: ETH_PRICE}();
        vm.stopPrank();
    }

    function test_MintWithETH_Revert_SoldOut() public {
        // Fill the event with different wallets
        for (uint256 i = 0; i < MAX_SUPPLY; i++) {
            address buyer = address(uint160(0x1000 + i));
            vm.deal(buyer, 1 ether);
            vm.prank(buyer);
            nft.mintWithETH{value: ETH_PRICE}();
        }

        assertEq(nft.totalMinted(), MAX_SUPPLY);

        // One more mint should revert
        vm.deal(mallory, 1 ether);
        vm.prank(mallory);
        vm.expectRevert(EventTicketNFT.SoldOut.selector);
        nft.mintWithETH{value: ETH_PRICE}();
    }

    //  3. MINTING WITH ERC-20

    function test_MintWithToken_HappyPath() public {
        vm.startPrank(alice);
        token.approve(address(nft), TOKEN_PRICE);
        nft.mintWithToken();
        vm.stopPrank();

        assertEq(nft.ownerOf(1),          alice);
        assertEq(token.balanceOf(address(nft)), TOKEN_PRICE);
    }

    function test_MintWithToken_EmitsTicketMintedEvent() public {
        vm.startPrank(alice);
        token.approve(address(nft), TOKEN_PRICE);

        vm.expectEmit(true, true, false, true);
        emit TicketMinted(alice, 1, true);
        nft.mintWithToken();
        vm.stopPrank();
    }

    function test_MintWithToken_Revert_NoApproval() public {
        // alice has NOT approved — transferFrom will revert inside MockERC20
        vm.prank(alice);
        vm.expectRevert(); // inner ERC-20 revert
        nft.mintWithToken();
    }

    function test_MintWithToken_Revert_WhenTokenNotSet() public {
        // Deploy a contract with no ERC-20 payment token
        vm.prank(deployer);
        EventTicketNFT ethOnly = new EventTicketNFT(
            "ETH Only",
            "ETH",
            BASE_URI,
            MAX_SUPPLY,
            WALLET_LIMIT,
            ETH_PRICE,
            address(0),  // <-- no token
            0
        );

        vm.prank(alice);
        vm.expectRevert(EventTicketNFT.TokenNotAccepted.selector);
        ethOnly.mintWithToken();
    }

    function test_MintWithToken_Revert_WalletLimit() public {
        vm.startPrank(alice);
        for (uint256 i = 0; i < WALLET_LIMIT; i++) {
            token.approve(address(nft), TOKEN_PRICE);
            nft.mintWithToken();
        }
        token.approve(address(nft), TOKEN_PRICE);
        vm.expectRevert(EventTicketNFT.WalletLimitReached.selector);
        nft.mintWithToken();
        vm.stopPrank();
    }

    //  4. ERC-721 TRANSFERS

    function test_TransferFrom_HappyPath() public {
        _aliceMints(1);

        vm.prank(alice);
        nft.transferFrom(alice, bob, 1);

        assertEq(nft.ownerOf(1),       bob);
        assertEq(nft.balanceOf(alice), 0);
        assertEq(nft.balanceOf(bob),   1);
    }

    function test_TransferFrom_Revert_NotAuthorised() public {
        _aliceMints(1);

        vm.prank(mallory);
        vm.expectRevert(EventTicketNFT.NotAuthorised.selector);
        nft.transferFrom(alice, mallory, 1);
    }

    function test_TransferFrom_Revert_ZeroAddress() public {
        _aliceMints(1);

        vm.prank(alice);
        vm.expectRevert(EventTicketNFT.ZeroAddress.selector);
        nft.transferFrom(alice, address(0), 1);
    }

    function test_Approve_And_TransferFrom() public {
        _aliceMints(1);

        vm.prank(alice);
        nft.approve(bob, 1);

        assertEq(nft.getApproved(1), bob);

        vm.prank(bob);
        nft.transferFrom(alice, carol, 1);

        assertEq(nft.ownerOf(1), carol);
        // Approval should be cleared after transfer
        assertEq(nft.getApproved(1), address(0));
    }

    function test_SetApprovalForAll() public {
        _aliceMints(1);
        _aliceMints(2);

        vm.prank(alice);
        nft.setApprovalForAll(bob, true);

        assertTrue(nft.isApprovedForAll(alice, bob));

        vm.prank(bob);
        nft.transferFrom(alice, carol, 1);

        assertEq(nft.ownerOf(1), carol);

        vm.prank(bob);
        nft.transferFrom(alice, carol, 2);

        assertEq(nft.ownerOf(2), carol);
    }

    function test_SetApprovalForAll_Revoke() public {
        _aliceMints(1);

        vm.prank(alice);
        nft.setApprovalForAll(bob, true);

        vm.prank(alice);
        nft.setApprovalForAll(bob, false);

        assertFalse(nft.isApprovedForAll(alice, bob));

        vm.prank(bob);
        vm.expectRevert(EventTicketNFT.NotAuthorised.selector);
        nft.transferFrom(alice, bob, 1);
    }

    function test_SafeTransferFrom_ToEOA() public {
        _aliceMints(1);

        vm.prank(alice);
        nft.safeTransferFrom(alice, bob, 1);

        assertEq(nft.ownerOf(1), bob);
    }

    function test_SafeTransferFrom_ToValidReceiver() public {
        _aliceMints(1);

        MockReceiver receiver = new MockReceiver(true);

        vm.prank(alice);
        nft.safeTransferFrom(alice, address(receiver), 1);

        assertEq(nft.ownerOf(1), address(receiver));
    }

    function test_SafeTransferFrom_Revert_BadReceiver() public {
        _aliceMints(1);

        MockReceiver badReceiver = new MockReceiver(false);

        vm.prank(alice);
        vm.expectRevert(EventTicketNFT.UnsafeRecipient.selector);
        nft.safeTransferFrom(alice, address(badReceiver), 1);
    }

    //  5. TOKEN URI

    function test_TokenURI_ReturnsCorrectFormat() public {
        _aliceMints(1);
        string memory uri = nft.tokenURI(1);
        assertEq(uri, string(abi.encodePacked(BASE_URI, "1.json")));
    }

    function test_TokenURI_MultipleTokens() public {
        _aliceMints(1);
        _bobMints(1);
        assertEq(nft.tokenURI(1), string(abi.encodePacked(BASE_URI, "1.json")));
        assertEq(nft.tokenURI(2), string(abi.encodePacked(BASE_URI, "2.json")));
    }

    function test_TokenURI_Revert_NonExistent() public {
        vm.expectRevert(EventTicketNFT.NonExistentToken.selector);
        nft.tokenURI(999);
    }

    //  6. ADMIN FUNCTIONS

    function test_SetPrices_ByOwner() public {
        vm.prank(deployer);
        nft.setPrices(0.02 ether, TOKEN_PRICE * 2);

        assertEq(nft.ethMintPrice(),   0.02 ether);
        assertEq(nft.tokenMintPrice(), TOKEN_PRICE * 2);
    }

    function test_SetPrices_Revert_NotOwner() public {
        vm.prank(mallory);
        vm.expectRevert(EventTicketNFT.NotOwner.selector);
        nft.setPrices(0.02 ether, TOKEN_PRICE);
    }

    function test_SetPaymentToken_ByOwner() public {
        MockERC20 newToken = new MockERC20();
        vm.prank(deployer);
        nft.setPaymentToken(address(newToken), TOKEN_PRICE * 3);

        assertEq(nft.paymentToken(),   address(newToken));
        assertEq(nft.tokenMintPrice(), TOKEN_PRICE * 3);
    }

    function test_SetWalletLimit_ByOwner() public {
        vm.prank(deployer);
        nft.setWalletLimit(5);
        assertEq(nft.walletLimit(), 5);
    }

    function test_SetWalletLimit_Revert_Zero() public {
        vm.prank(deployer);
        vm.expectRevert(EventTicketNFT.WalletLimitReached.selector);
        nft.setWalletLimit(0);
    }

    function test_SetWalletLimit_Revert_ExceedsSupply() public {
        vm.prank(deployer);
        vm.expectRevert(EventTicketNFT.WalletLimitReached.selector);
        nft.setWalletLimit(MAX_SUPPLY + 1);
    }

    function test_SetBaseURI_ByOwner() public {
        _aliceMints(1);

        vm.prank(deployer);
        nft.setBaseURI("ipfs://NewCID/");

        assertEq(nft.tokenURI(1), "ipfs://NewCID/1.json");
    }

    function test_WithdrawETH_ByOwner() public {
        _aliceMints(2);  // 2 × 0.01 = 0.02 ETH in contract

        uint256 before = deployer.balance;

        vm.prank(deployer);
        nft.withdrawETH();

        assertEq(address(nft).balance, 0);
        assertEq(deployer.balance, before + 2 * ETH_PRICE);
    }

    function test_WithdrawETH_Revert_NotOwner() public {
        _aliceMints(1);

        vm.prank(mallory);
        vm.expectRevert(EventTicketNFT.NotOwner.selector);
        nft.withdrawETH();
    }

    function test_WithdrawToken_ByOwner() public {
        vm.startPrank(alice);
        token.approve(address(nft), TOKEN_PRICE);
        nft.mintWithToken();
        vm.stopPrank();

        assertEq(token.balanceOf(address(nft)), TOKEN_PRICE);

        vm.prank(deployer);
        nft.withdrawToken(address(token));

        assertEq(token.balanceOf(address(nft)), 0);
        assertEq(token.balanceOf(deployer),     TOKEN_PRICE);
    }

    function test_WithdrawToken_Revert_NotOwner() public {
        vm.prank(mallory);
        vm.expectRevert(EventTicketNFT.NotOwner.selector);
        nft.withdrawToken(address(token));
    }

    function test_TransferOwnership() public {
        vm.prank(deployer);
        nft.transferOwnership(alice);
        assertEq(nft.owner(), alice);
    }

    function test_TransferOwnership_Revert_ZeroAddress() public {
        vm.prank(deployer);
        vm.expectRevert(EventTicketNFT.ZeroAddress.selector);
        nft.transferOwnership(address(0));
    }

    function test_TransferOwnership_Revert_NotOwner() public {
        vm.prank(mallory);
        vm.expectRevert(EventTicketNFT.NotOwner.selector);
        nft.transferOwnership(mallory);
    }

    //  7. EDGE CASES

    function test_Revert_DirectETHTransfer() public {
        vm.prank(alice);
        vm.expectRevert(EventTicketNFT.InsufficientETH.selector);
        address(nft).call{value: 1 ether}("");
    }

    function test_BalanceOf_Revert_ZeroAddress() public {
        vm.expectRevert(EventTicketNFT.ZeroAddress.selector);
        nft.balanceOf(address(0));
    }

    function test_OwnerOf_Revert_NonExistentToken() public {
        vm.expectRevert(EventTicketNFT.NonExistentToken.selector);
        nft.ownerOf(999);
    }

    function test_GetApproved_Revert_NonExistentToken() public {
        vm.expectRevert(EventTicketNFT.NonExistentToken.selector);
        nft.getApproved(999);
    }

    function test_SellOut_ExactMaxSupply() public {
        for (uint256 i = 0; i < MAX_SUPPLY; i++) {
            address buyer = address(uint160(0x2000 + i));
            vm.deal(buyer, 1 ether);
            vm.prank(buyer);
            nft.mintWithETH{value: ETH_PRICE}();
        }
        assertEq(nft.totalMinted(), MAX_SUPPLY);
    }

    function test_DifferentWallets_MintIndependently() public {
        _aliceMints(WALLET_LIMIT);
        _bobMints(WALLET_LIMIT);

        assertEq(nft.balanceOf(alice), WALLET_LIMIT);
        assertEq(nft.balanceOf(bob),   WALLET_LIMIT);
        assertEq(nft.totalMinted(),    WALLET_LIMIT * 2);
    }

    function test_PriceChange_AffectsNextMint() public {
        vm.prank(deployer);
        nft.setPrices(0.02 ether, TOKEN_PRICE);

        // Old price should now fail
        vm.prank(alice);
        vm.expectRevert(EventTicketNFT.InsufficientETH.selector);
        nft.mintWithETH{value: 0.01 ether}();

        // New price should work
        vm.prank(alice);
        nft.mintWithETH{value: 0.02 ether}();
        assertEq(nft.ownerOf(1), alice);
    }

    //  HELPERS

    function _aliceMints(uint256 count) internal {
        vm.startPrank(alice);
        for (uint256 i = 0; i < count; i++) {
            nft.mintWithETH{value: ETH_PRICE}();
        }
        vm.stopPrank();
    }

    function _bobMints(uint256 count) internal {
        vm.startPrank(bob);
        for (uint256 i = 0; i < count; i++) {
            nft.mintWithETH{value: ETH_PRICE}();
        }
        vm.stopPrank();
    }

    // Re-declare events so expectEmit can reference them
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event TicketMinted(address indexed buyer, uint256 indexed tokenId, bool paidInToken);
}

//  Helper: mock ERC-721 receiver contract

contract MockReceiver {
    bool private _accept;

    constructor(bool accept_) { _accept = accept_; }

    function onERC721Received(
        address,
        address,
        uint256,
        bytes calldata
    ) external view returns (bytes4) {
        if (_accept) return this.onERC721Received.selector;
        return 0xdeadbeef; // wrong selector → should trigger UnsafeRecipient
    }
}
