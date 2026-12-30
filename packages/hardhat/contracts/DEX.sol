// SPDX-License-Identifier: MIT
pragma solidity 0.8.20; //Do not change the solidity version as it negatively impacts submission grading

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract DEX {
    /////////////////
    /// Errors //////
    /////////////////

    error DexAlreadyInitialized();
    error TokenTransferFailed();
    error InvalidEthAmount();
    error InvalidTokenAmount();
    error InsufficientTokenBalance(uint256 available, uint256 required);
    error InsufficientTokenAllowance(uint256 available, uint256 required);
    error EthTransferFailed(address to, uint256 amount);
    error InsufficientLiquidity(uint256 available, uint256 required);

    //////////////////////
    /// State Variables //
    //////////////////////

    IERC20 public immutable token;
    uint256 public totalLiquidity;
    mapping(address => uint256) public liquidity;

    ////////////////
    /// Events /////
    ////////////////

    event EthToTokenSwap(address swapper, uint256 tokenOutput, uint256 ethInput);
    event TokenToEthSwap(address swapper, uint256 tokensInput, uint256 ethOutput);
    event LiquidityProvided(address liquidityProvider, uint256 liquidityMinted, uint256 ethInput, uint256 tokensInput);
    event LiquidityRemoved(
        address liquidityRemover,
        uint256 liquidityWithdrawn,
        uint256 tokensOutput,
        uint256 ethOutput
    );

    ///////////////////
    /// Constructor ///
    ///////////////////

    constructor(address tokenAddr) {
        token = IERC20(tokenAddr);
    }

    ///////////////////
    /// Functions /////
    ///////////////////

    /// @notice Seed the pool with ETH and tokens. Can only be done once.
    function init(uint256 tokens) public payable returns (uint256 initialLiquidity) {
        if (totalLiquidity != 0) revert DexAlreadyInitialized();

        // msg.value is already part of the contract balance here
        initialLiquidity = address(this).balance;
        totalLiquidity = initialLiquidity;
        liquidity[msg.sender] = initialLiquidity;

        if (!token.transferFrom(msg.sender, address(this), tokens)) revert TokenTransferFailed();
    }

    /// @notice Output amount for a given input, following x * y = k with a 0.3% fee on the input
    function price(uint256 xInput, uint256 xReserves, uint256 yReserves) public pure returns (uint256 yOutput) {
        uint256 xInputWithFee = xInput * 997;
        uint256 numerator = xInputWithFee * yReserves;
        uint256 denominator = (xReserves * 1000) + xInputWithFee;
        yOutput = numerator / denominator;
    }

    function getLiquidity(address lp) public view returns (uint256 lpLiquidity) {
        lpLiquidity = liquidity[lp];
    }

    /// @notice Swap ETH for tokens
    function ethToToken() public payable returns (uint256 tokenOutput) {
        if (msg.value == 0) revert InvalidEthAmount();

        // Reserve before this swap: the balance already includes msg.value
        uint256 ethReserve = address(this).balance - msg.value;
        tokenOutput = price(msg.value, ethReserve, token.balanceOf(address(this)));

        if (!token.transfer(msg.sender, tokenOutput)) revert TokenTransferFailed();
        emit EthToTokenSwap(msg.sender, tokenOutput, msg.value);
    }

    /// @notice Swap tokens for ETH. The caller must approve this contract first.
    function tokenToEth(uint256 tokenInput) public returns (uint256 ethOutput) {
        if (tokenInput == 0) revert InvalidTokenAmount();
        _checkTokens(msg.sender, tokenInput);

        ethOutput = price(tokenInput, token.balanceOf(address(this)), address(this).balance);

        if (!token.transferFrom(msg.sender, address(this), tokenInput)) revert TokenTransferFailed();
        _sendEth(msg.sender, ethOutput);
        emit TokenToEthSwap(msg.sender, tokenInput, ethOutput);
    }

    /// @notice Add ETH and the matching amount of tokens to the pool
    function deposit() public payable returns (uint256 tokensDeposited) {
        if (msg.value == 0) revert InvalidEthAmount();

        uint256 ethReserve = address(this).balance - msg.value;
        uint256 tokenReserve = token.balanceOf(address(this));

        // Integer division rounds down, so add 1 wei to never under-collateralize the pool
        tokensDeposited = ((msg.value * tokenReserve) / ethReserve) + 1;
        _checkTokens(msg.sender, tokensDeposited);

        uint256 liquidityMinted = (msg.value * totalLiquidity) / ethReserve;
        liquidity[msg.sender] += liquidityMinted;
        totalLiquidity += liquidityMinted;

        if (!token.transferFrom(msg.sender, address(this), tokensDeposited)) revert TokenTransferFailed();
        emit LiquidityProvided(msg.sender, liquidityMinted, msg.value, tokensDeposited);
    }

    /// @notice Burn liquidity and receive the matching share of both reserves
    function withdraw(uint256 amount) public returns (uint256 ethAmount, uint256 tokenAmount) {
        uint256 available = liquidity[msg.sender];
        if (available < amount) revert InsufficientLiquidity(available, amount);

        ethAmount = (amount * address(this).balance) / totalLiquidity;
        tokenAmount = (amount * token.balanceOf(address(this))) / totalLiquidity;

        // Update state before any external call
        liquidity[msg.sender] = available - amount;
        totalLiquidity -= amount;

        _sendEth(msg.sender, ethAmount);
        if (!token.transfer(msg.sender, tokenAmount)) revert TokenTransferFailed();
        emit LiquidityRemoved(msg.sender, amount, tokenAmount, ethAmount);
    }

    function _checkTokens(address owner, uint256 required) private view {
        uint256 balance = token.balanceOf(owner);
        if (balance < required) revert InsufficientTokenBalance(balance, required);
        uint256 allowance = token.allowance(owner, address(this));
        if (allowance < required) revert InsufficientTokenAllowance(allowance, required);
    }

    function _sendEth(address to, uint256 amount) private {
        (bool sent, ) = payable(to).call{ value: amount }("");
        if (!sent) revert EthTransferFailed(to, amount);
    }
}
