// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Fixed-supply demo. Only the constructor creates tokens.
contract DuneToken is ERC20 {
    uint256 public constant INITIAL_SUPPLY = 1_000_000 * 10 ** 18;

    /// @param treasury Account receiving the entire supply, independent of the deployer.
    constructor(address treasury) ERC20("Dune Token", "DUNE") {
        _mint(treasury, INITIAL_SUPPLY);
    }
}
