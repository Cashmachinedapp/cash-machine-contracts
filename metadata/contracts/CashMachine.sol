// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/* =========================================================================
   

    8 8                                                                
 ad88888ba     ,ad8888ba,         db         ad88888ba   88        88  
d8" 8 8 "8b   d8"'    `"8b       d88b       d8"     "8b  88        88  
Y8, 8 8      d8'                d8'`8b      Y8,          88        88  
`Y8a8a8a,    88                d8'  `8b     `Y8aaaaa,    88aaaaaaaa88  
  `"8"8"8b,  88               d8YaaaaY8b      `"""""8b,  88""""""""88  
    8 8 `8b  Y8,             d8""""""""8b           `8b  88        88  
Y8a 8 8 a8P   Y8a.    .a8P  d8'        `8b  Y8a     a8P  88        88  
 "Y88888P"     `"Y8888Y"'  d8'          `8b  "Y88888P"   88        88  
    8 8                                                                
                                                                       


   CashMachine  (CASH) — Community-voted withdrawal limits
   https://www.cashmachine.cash
   https://x.com/CashMachinedApp
   https://t.me/CashMachinedApp
   ========================================================================= */

contract CashMachine is ERC20, Ownable {

/* --------------------------------------------------------------------- */
/*  CONFIG                                                               */
/* --------------------------------------------------------------------- */

    bool public tradingEnabled = false;
    bool public sniperProtection = true;

    uint256 public sellCooldown = 48 hours;
    uint256 public maxSellPercent = 1;

    uint256 public voteCooldown = 12 hours;
    uint256[] public voteOptions = [1, 5, 10, 25, 50, 70, 90, 100];
    mapping(uint256 => uint256) public voteTallies;
    mapping(address => uint256[]) public voteHistory;
    mapping(address => uint256) public lastVoteTime;
    uint256 public lastSellLimitUpdate;

    
    event CycleReset(uint256 newPercent, uint256 timestamp);
    event Voted(address indexed voter, uint256 vote, uint256 weight);
    event DebugTopVote(uint256 topVote, uint256 topTally);
    

    mapping(address => uint256) public lastVote;
    uint256 public lockedWithdrawPercent;
    uint256 constant COOLDOWN_TIME = 12 hours;
    uint256 constant CYCLE_LENGTH = 48 hours;
    uint256 public lastCycleTimestamp;


    mapping(address => uint256) public lastSellTime;
    mapping(address => bool) public blacklist;
    mapping(address => bool) public noLimit;
    mapping(address => bool) public exemptFromTransferBlock;
    mapping(address => bool) public exemptFromSellCooldown;
    mapping(address => bool) public canTransferOnly;



    address public lpPair;
    address public devWallet = 0x7458f2d946fC76b216Aac75DDA41248007b42C00;


/* --------------------------------------------------------------------- */
/*  INIT                                                                 */
/* --------------------------------------------------------------------- */

    constructor() ERC20("CashMachine", "CASH") Ownable(msg.sender) {
        _mint(msg.sender, 1_000_000 * 10 ** decimals());
        noLimit[msg.sender] = true;
        noLimit[address(this)] = true;
    lastCycleTimestamp = block.timestamp; // 
    }

    

/* --------------------------------------------------------------------- */
/*  SETTINGS                                                             */
/* --------------------------------------------------------------------- */

    function setTrading(bool on) external onlyOwner {
        tradingEnabled = on;
    }

    function setSniperProtection(bool on) external onlyOwner {
        sniperProtection = on;
    }

    function setLpPair(address pair, bool enable) external onlyOwner {
        lpPair = pair;
        noLimit[pair] = enable;
    }

    function setBlacklist(address a, bool f) external onlyOwner {
        blacklist[a] = f;
    }

    function setNoLimit(address a, bool f) external onlyOwner {
        noLimit[a] = f;
    }

    
    function setExemptFromTransferBlock(address _addr, bool _exempt) external onlyOwner {
    exemptFromTransferBlock[_addr] = _exempt;
}

    function setExemptFromSellCooldown(address _addr, bool _exempt) external onlyOwner {
    exemptFromSellCooldown[_addr] = _exempt;
}

    function setCanTransferOnly(address _addr, bool _enabled) external onlyOwner {
    canTransferOnly[_addr] = _enabled;
}

    function recoverERC20(address token, uint256 amount) external onlyOwner {
    IERC20(token).transfer(msg.sender, amount);
}

    function recoverNative(uint256 amount) external onlyOwner {
    payable(msg.sender).transfer(amount);
}

    function transferToDev(uint256 amount) external {
    _transfer(msg.sender, devWallet, amount);
}



    function setCooldowns(uint vCd, uint sCd) external onlyOwner {
        voteCooldown = vCd;
        sellCooldown = sCd;
    }

    function setMaxSellPercent(uint pct) external onlyOwner {
        require(pct <= 100, "CASH: max 100");
        maxSellPercent = pct;
    }

    function _applyTopVote() internal {

    uint256 topVote = voteOptions[0];
    uint256 topTally = voteTallies[topVote];

    for (uint i = 1; i < voteOptions.length; i++) {
        uint256 opt = voteOptions[i];
        if (voteTallies[opt] > topTally) {
            topTally = voteTallies[opt];
            topVote = opt;
        }
    }

    emit DebugTopVote(topVote, topTally);
   
    lockedWithdrawPercent = topVote;
    maxSellPercent = topVote;
    emit CycleReset(topVote, block.timestamp); 

    }
 
    function resetCycle() external onlyOwner {
    require(block.timestamp >= lastCycleTimestamp + CYCLE_LENGTH, "Cycle not yet complete");
    _applyTopVote();
    _resetTallies();
    lastCycleTimestamp = block.timestamp;
    }

    function getLockedWithdrawPercent () external view returns (uint256) {
        return lockedWithdrawPercent;
    }

    function _validOption(uint256 pct) internal view returns (bool) {
    for (uint i = 0; i < voteOptions.length; i++) {
        if (voteOptions[i] == pct) {
            return true;
        }
    }
    return false;
    }


    function devForceReset() external onlyOwner {
    _applyTopVote();
    _resetTallies();
    lastCycleTimestamp = block.timestamp;
    }
    
   function _resetTallies() internal {
    for (uint i = 0; i < voteOptions.length; i++) {
        voteTallies[voteOptions[i]] = 0;
    }
    // delete voteOptions; // 
    }


    

    function getUserVoteData(address user) external view returns (
    uint lastVoteTimestamp,
    uint lastVotePercent
    ) {
    return (lastVoteTime[user], lastVote[user]);
    }




/* --------------------------------------------------------------------- */
/*  VOTING                                                               */
/* --------------------------------------------------------------------- */

   function vote(uint256 pct) external {
    require(!blacklist[msg.sender], "CASH: blacklisted");
    require(_validOption(pct), "CASH: invalid option");
    require(balanceOf(msg.sender) > 0, "CASH: no balance");
    require(block.timestamp >= lastVoteTime[msg.sender] + voteCooldown, "CASH: vote cooldown");

    
    if (block.timestamp >= lastCycleTimestamp + CYCLE_LENGTH) {
        _applyTopVote();
        _resetTallies();
        lastCycleTimestamp = block.timestamp;
    }

    
    uint256 weight = balanceOf(msg.sender);
    voteTallies[pct] += weight;

    voteHistory[msg.sender].push(pct);
    lastVoteTime[msg.sender] = block.timestamp;
    lastVote[msg.sender] = pct;

    emit Voted(msg.sender, pct, weight);
}


/* --------------------------------------------------------------------- */
/*  CORE TRANSFER LOGIC                                                  */
/* --------------------------------------------------------------------- */

    function _update(address from, address to, uint256 amount)
        internal
        override
    {
        if (from == address(0) || to == address(0)) {
            super._update(from, to, amount);
            return;
        }

        if (sniperProtection) {
            require(tradingEnabled || noLimit[from] || noLimit[to],
                "CASH: trading not yet enabled");
        }

        require(!blacklist[from] && !blacklist[to], "CASH: blacklisted");

        bool isSell = (to == lpPair);

        if (isSell && !noLimit[from]) {
            uint256 allowed = (balanceOf(from) * maxSellPercent) / 100;
            require(amount <= allowed, "CASH: exceeds limit");
            if (!exemptFromSellCooldown[from]) {
        require(block.timestamp >= lastSellTime[from] + sellCooldown, "CASH: sell cooldown");
}

            lastSellTime[from] = block.timestamp;
        }

       if (
    !isSell &&
    !noLimit[from] &&
    !noLimit[to] &&
    !canTransferOnly[from] &&
    !canTransferOnly[to] &&
    to != devWallet
) {
    revert("CASH: transfers disabled (except to dev wallet)");
}



        super._update(from, to, amount);
    }
}
