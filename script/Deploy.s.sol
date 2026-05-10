// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {EventTicketNFT} from "../src/EventTicketNFT.sol";

/// @title  DeployEventTicketNFT
/// @notice Deploys EventTicketNFT to Sepolia (or any configured network).
///
/// Usage (from project root):
///   forge script script/Deploy.s.sol \
///     --rpc-url $SEPOLIA_RPC_URL     \
///     --private-key $PRIVATE_KEY     \
///     --broadcast                    \
///     --verify                       \
///     --etherscan-api-key $ETHERSCAN_API_KEY \
///     -vvvv
///
/// All configurable values are read from environment variables so the script
/// is safe to commit — no secrets baked in.
contract DeployEventTicketNFT is Script {

    // ── Deployment parameters ───
    // Override any of these by exporting the matching env var before running.

    string  constant DEFAULT_NAME         = "SolanaBreaker Fest 2025";
    string  constant DEFAULT_SYMBOL       = "SBFEST";
    string  constant DEFAULT_BASE_URI     = "ipfs://bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi/";

    uint256 constant DEFAULT_MAX_SUPPLY   = 500;          // 500 tickets
    uint256 constant DEFAULT_WALLET_LIMIT = 3;            // max 3 per wallet
    uint256 constant DEFAULT_ETH_PRICE    = 0.005 ether;  // 0.005 ETH per ticket

    // Set PAYMENT_TOKEN env var to an ERC-20 address; leave blank for ETH-only.
    // Set TOKEN_PRICE env var to the ERC-20 amount (in base units, e.g. 5_000_000 = 5 USDC).
    uint256 constant DEFAULT_TOKEN_PRICE  = 5_000_000;    // 5 USDC (6 decimals)



    function run() external returns (EventTicketNFT nft) {
        // ── Read optional env overrides ───
        string  memory tokenName     = _envStringOr("NFT_NAME",    DEFAULT_NAME);
        string  memory tokenSymbol   = _envStringOr("NFT_SYMBOL",  DEFAULT_SYMBOL);
        string  memory baseURI       = _envStringOr("NFT_BASE_URI",DEFAULT_BASE_URI);
        uint256 maxSupply            = _envUintOr("MAX_SUPPLY",    DEFAULT_MAX_SUPPLY);
        uint256 walletLimit          = _envUintOr("WALLET_LIMIT",  DEFAULT_WALLET_LIMIT);
        uint256 ethPrice             = _envUintOr("ETH_PRICE",     DEFAULT_ETH_PRICE);
        address paymentToken         = _envAddressOr("PAYMENT_TOKEN", address(0));
        uint256 tokenPrice           = _envUintOr("TOKEN_PRICE",   DEFAULT_TOKEN_PRICE);

        console.log("=== EventTicketNFT Deployment ===");
        console.log("Network       :", block.chainid);
        console.log("Deployer      :", msg.sender);
        console.log("Name          :", tokenName);
        console.log("Symbol        :", tokenSymbol);
        console.log("Max supply    :", maxSupply);
        console.log("Wallet limit  :", walletLimit);
        console.log("ETH price     :", ethPrice);
        console.log("Payment token :", paymentToken);
        console.log("Token price   :", tokenPrice);
        console.log("Base URI      :", baseURI);

        vm.startBroadcast();

        nft = new EventTicketNFT(
            tokenName,
            tokenSymbol,
            baseURI,
            maxSupply,
            walletLimit,
            ethPrice,
            paymentToken,
            tokenPrice
        );

        vm.stopBroadcast();

        console.log("");
        console.log("EventTicketNFT deployed to:", address(nft));
        console.log("Owner                     :", nft.owner());
        console.log("");
        console.log("Verify with:");
        console.log(
            string(abi.encodePacked(
                "forge verify-contract ",
                _toHexString(address(nft)),
                " src/EventTicketNFT.sol:EventTicketNFT",
                " --chain sepolia",
                " --etherscan-api-key $ETHERSCAN_API_KEY"
            ))
        );
    }

    // ── Env helpers ───

    function _envStringOr(string memory key, string memory fallback_)
        internal view returns (string memory)
    {
        try vm.envString(key) returns (string memory val) {
            if (bytes(val).length > 0) return val;
        } catch {}
        return fallback_;
    }

    function _envUintOr(string memory key, uint256 fallback_)
        internal view returns (uint256)
    {
        try vm.envUint(key) returns (uint256 val) {
            return val;
        } catch {}
        return fallback_;
    }

    function _envAddressOr(string memory key, address fallback_)
        internal view returns (address)
    {
        try vm.envAddress(key) returns (address val) {
            if (val != address(0)) return val;
        } catch {}
        return fallback_;
    }

    function _toHexString(address addr) internal pure returns (string memory) {
        bytes memory buffer = new bytes(42);
        buffer[0] = "0";
        buffer[1] = "x";
        for (uint256 i = 0; i < 20; i++) {
            uint8 b = uint8(uint160(addr) >> (8 * (19 - i)));
            buffer[2 + 2 * i]     = _hexChar(b >> 4);
            buffer[2 + 2 * i + 1] = _hexChar(b & 0x0f);
        }
        return string(buffer);
    }

    function _hexChar(uint8 v) internal pure returns (bytes1) {
        return v < 10 ? bytes1(v + 48) : bytes1(v + 87);
    }
}
