// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/SessionVault.sol";
import "../src/MockUSD.sol";

contract SessionVaultTest is Test {
    SessionVault vault;
    MockUSD token;
    address owner = address(0xA11CE);
    address agent = address(0xA6E17);
    address recipient = address(0xBEEF);
    address stranger = address(0x5EED);

    uint256 constant PER_TX = 50e6; // 50 mUSD
    uint256 constant DAILY = 100e6; // 100 mUSD

    function setUp() public {
        vm.startPrank(owner);
        token = new MockUSD();
        vault = new SessionVault(address(token));
        token.mint(owner, 1_000_000e6);
        token.approve(address(vault), type(uint256).max);
        vm.stopPrank();
    }

    function _session() internal returns (uint256 id) {
        address[] memory recips = new address[](1);
        recips[0] = recipient;
        vm.prank(owner);
        id = vault.createSession(agent, PER_TX, DAILY, block.timestamp + 1 days, recips);
    }

    function testCreateSession() public {
        uint256 id = _session();
        (address a, uint256 p, uint256 d, uint256 e,,,,,) = vault.sessions(id);
        assertEq(a, agent);
        assertEq(p, PER_TX);
        assertEq(d, DAILY);
        assertGt(e, block.timestamp);
        assertTrue(vault.isSessionUsable(id));
    }

    function testCreateSessionNonOwnerReverts() public {
        address[] memory recips = new address[](0);
        vm.prank(stranger);
        vm.expectRevert(ISessionVault.NotOwner.selector);
        vault.createSession(agent, PER_TX, DAILY, block.timestamp + 1 days, recips);
    }

    function testFundAndPayHappyPath() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        assertEq(vault.sessionBalanceOf(id), 100e6);
        vm.prank(agent);
        vault.pay(id, recipient, 40e6, bytes32("order-1"));
        assertEq(token.balanceOf(recipient), 40e6);
        assertEq(vault.sessionBalanceOf(id), 60e6);
        assertEq(vault.remainingTodayOf(id), 60e6);
    }

    function testPayExceedsPerTxCapReverts() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(agent);
        vm.expectRevert(ISessionVault.ExceedsPerTxCap.selector);
        vault.pay(id, recipient, 51e6, bytes32("order-1"));
    }

    function testPayExceedsDailyCapReverts() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 200e6);
        vm.prank(agent);
        vault.pay(id, recipient, 50e6, bytes32("order-1"));
        vm.prank(agent);
        vault.pay(id, recipient, 50e6, bytes32("order-2"));
        vm.prank(agent);
        vm.expectRevert(ISessionVault.ExceedsDailyCap.selector);
        vault.pay(id, recipient, 1e6, bytes32("order-3"));
    }

    function testPayNonAllowlistedReverts() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(agent);
        vm.expectRevert(ISessionVault.RecipientNotAllowlisted.selector);
        vault.pay(id, stranger, 10e6, bytes32("order-1"));
    }

    function testPayNonAgentReverts() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(stranger);
        vm.expectRevert(ISessionVault.NotSessionAgent.selector);
        vault.pay(id, recipient, 10e6, bytes32("order-1"));
    }

    function testPayOrderReplayReverts() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(agent);
        vault.pay(id, recipient, 10e6, bytes32("order-1"));
        vm.prank(agent);
        vm.expectRevert(ISessionVault.OrderAlreadyPaid.selector);
        vault.pay(id, recipient, 10e6, bytes32("order-1"));
    }

    function testRevokeBlocksPay() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(owner);
        vault.revokeSession(id);
        assertFalse(vault.isSessionUsable(id));
        vm.prank(agent);
        vm.expectRevert(ISessionVault.SessionAlreadyRevoked.selector);
        vault.pay(id, recipient, 10e6, bytes32("order-1"));
    }

    function testExpiryBlocksPay() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.warp(block.timestamp + 2 days);
        vm.prank(agent);
        vm.expectRevert(ISessionVault.SessionExpired.selector);
        vault.pay(id, recipient, 10e6, bytes32("order-1"));
    }

    function testFreezeBlocksPayAndUnfreezeResumes() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(owner);
        vault.freeze();
        vm.prank(agent);
        vm.expectRevert(ISessionVault.ContractFrozen.selector);
        vault.pay(id, recipient, 10e6, bytes32("order-1"));
        vm.prank(owner);
        vault.unfreeze();
        vm.prank(agent);
        vault.pay(id, recipient, 10e6, bytes32("order-1"));
        assertEq(token.balanceOf(recipient), 10e6);
    }

    function testDailyCapResetsNextDay() public {
        // Session needs a longer expiry than the warp below (default helper
        // sessions expire after 1 day, and this test warps past that).
        address[] memory recips = new address[](1);
        recips[0] = recipient;
        vm.prank(owner);
        uint256 id = vault.createSession(agent, PER_TX, DAILY, block.timestamp + 7 days, recips);
        vm.prank(owner);
        vault.fundSession(id, 200e6);
        vm.prank(agent);
        vault.pay(id, recipient, 50e6, bytes32("order-1"));
        vm.prank(agent);
        vault.pay(id, recipient, 50e6, bytes32("order-2"));
        vm.warp(block.timestamp + 1 days + 1);
        assertEq(vault.remainingTodayOf(id), DAILY);
        vm.prank(agent);
        vault.pay(id, recipient, 50e6, bytes32("order-3"));
        assertEq(token.balanceOf(recipient), 150e6);
    }

    function testRecoverSessionFundsAfterRevoke() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(agent);
        vault.pay(id, recipient, 40e6, bytes32("order-1")); // 60e6 left
        vm.prank(owner);
        vault.revokeSession(id);
        uint256 ownerBefore = token.balanceOf(owner);
        vm.prank(owner);
        vm.expectEmit(true, true, false, true, address(vault));
        emit ISessionVault.SessionFundsRecovered(id, owner, 60e6);
        vault.recoverSessionFunds(id);
        assertEq(token.balanceOf(owner), ownerBefore + 60e6);
        assertEq(vault.sessionBalanceOf(id), 0);
        // Second recovery reverts: nothing left to reclaim.
        vm.prank(owner);
        vm.expectRevert(ISessionVault.AmountZero.selector);
        vault.recoverSessionFunds(id);
    }

    function testRecoverSessionFundsAfterExpiry() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.warp(block.timestamp + 2 days);
        uint256 ownerBefore = token.balanceOf(owner);
        vm.prank(owner);
        vault.recoverSessionFunds(id);
        assertEq(token.balanceOf(owner), ownerBefore + 100e6);
        assertEq(vault.sessionBalanceOf(id), 0);
    }

    function testRecoverSessionFundsRevertsOnLiveSession() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(owner);
        vm.expectRevert(ISessionVault.SessionStillActive.selector);
        vault.recoverSessionFunds(id);
    }

    function testRecoverSessionFundsRevertsNonOwner() public {
        uint256 id = _session();
        vm.prank(owner);
        vault.fundSession(id, 100e6);
        vm.prank(owner);
        vault.revokeSession(id);
        vm.prank(stranger);
        vm.expectRevert(ISessionVault.NotOwner.selector);
        vault.recoverSessionFunds(id);
    }
}
