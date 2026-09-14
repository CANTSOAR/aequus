// Generated from deployments/abis/Market.json — do not edit by hand.
export const marketAbi = [
  {
    "type": "constructor",
    "inputs": [
      {
        "name": "token_",
        "type": "address",
        "internalType": "contract IERC20"
      },
      {
        "name": "params_",
        "type": "tuple",
        "internalType": "struct Market.Params",
        "components": [
          {
            "name": "tradeFeeBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "initialMarginBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "maintenanceMarginBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "liqFeeBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "minDivergenceBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "accuracyBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "baseBondBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "maxBondBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "maxBondDivergenceBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "disputeWindow",
            "type": "uint64",
            "internalType": "uint64"
          },
          {
            "name": "bondFloor",
            "type": "uint96",
            "internalType": "uint96"
          },
          {
            "name": "depthFactor",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "minQuoteDepth",
            "type": "uint96",
            "internalType": "uint96"
          },
          {
            "name": "twapWindow",
            "type": "uint32",
            "internalType": "uint32"
          },
          {
            "name": "maxUndisputedMoveBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "undisputedForfeitBps",
            "type": "uint16",
            "internalType": "uint16"
          },
          {
            "name": "challengeCooldown",
            "type": "uint32",
            "internalType": "uint32"
          }
        ]
      },
      {
        "name": "resolver_",
        "type": "address",
        "internalType": "contract IResolver"
      },
      {
        "name": "factory_",
        "type": "address",
        "internalType": "address"
      },
      {
        "name": "assetName_",
        "type": "string",
        "internalType": "string"
      },
      {
        "name": "initialPriceWad",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "genesis_",
        "type": "bool",
        "internalType": "bool"
      },
      {
        "name": "vammDeployer_",
        "type": "address",
        "internalType": "address"
      },
      {
        "name": "vaultDeployer_",
        "type": "address",
        "internalType": "address"
      }
    ],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "addMargin",
    "inputs": [
      {
        "name": "amount",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "assetName",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "string",
        "internalType": "string"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "challengeCount",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "challengeResults",
    "inputs": [
      {
        "name": "",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [
      {
        "name": "resolved",
        "type": "bool",
        "internalType": "bool"
      },
      {
        "name": "wasDisputed",
        "type": "bool",
        "internalType": "bool"
      },
      {
        "name": "challengerWon",
        "type": "bool",
        "internalType": "bool"
      },
      {
        "name": "resolvedPriceWad",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "payout",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "closeAndWithdraw",
    "inputs": [],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "closePosition",
    "inputs": [],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "currentChallenge",
    "inputs": [],
    "outputs": [
      {
        "name": "challenger",
        "type": "address",
        "internalType": "address"
      },
      {
        "name": "claimWad",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "priceAtFile",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "bond",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "filedAt",
        "type": "uint64",
        "internalType": "uint64"
      },
      {
        "name": "disputeCutoff",
        "type": "uint64",
        "internalType": "uint64"
      },
      {
        "name": "isGenesis",
        "type": "bool",
        "internalType": "bool"
      },
      {
        "name": "phase",
        "type": "uint8",
        "internalType": "enum Market.ChallengePhase"
      },
      {
        "name": "disputer",
        "type": "address",
        "internalType": "address"
      },
      {
        "name": "voteId",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "currentChallengeId",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "deposit",
    "inputs": [
      {
        "name": "amount",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "depositAndOpen",
    "inputs": [
      {
        "name": "isLong",
        "type": "bool",
        "internalType": "bool"
      },
      {
        "name": "margin",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "leverageBps",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "factory",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "address"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "fileChallenge",
    "inputs": [
      {
        "name": "claimWad",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "getCurrentChallenge",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "tuple",
        "internalType": "struct Market.Challenge",
        "components": [
          {
            "name": "challenger",
            "type": "address",
            "internalType": "address"
          },
          {
            "name": "claimWad",
            "type": "uint256",
            "internalType": "uint256"
          },
          {
            "name": "priceAtFile",
            "type": "uint256",
            "internalType": "uint256"
          },
          {
            "name": "bond",
            "type": "uint256",
            "internalType": "uint256"
          },
          {
            "name": "filedAt",
            "type": "uint64",
            "internalType": "uint64"
          },
          {
            "name": "disputeCutoff",
            "type": "uint64",
            "internalType": "uint64"
          },
          {
            "name": "isGenesis",
            "type": "bool",
            "internalType": "bool"
          },
          {
            "name": "phase",
            "type": "uint8",
            "internalType": "enum Market.ChallengePhase"
          },
          {
            "name": "disputer",
            "type": "address",
            "internalType": "address"
          },
          {
            "name": "voteId",
            "type": "uint256",
            "internalType": "uint256"
          }
        ]
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "initGenesis",
    "inputs": [
      {
        "name": "creator",
        "type": "address",
        "internalType": "address"
      },
      {
        "name": "gateAmount",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "lastResolvedAt",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "uint64",
        "internalType": "uint64"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "liquidate",
    "inputs": [
      {
        "name": "trader",
        "type": "address",
        "internalType": "address"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "markPrice",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "matchDispute",
    "inputs": [],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "openPosition",
    "inputs": [
      {
        "name": "isLong",
        "type": "bool",
        "internalType": "bool"
      },
      {
        "name": "margin",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "leverageBps",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "params",
    "inputs": [],
    "outputs": [
      {
        "name": "tradeFeeBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "initialMarginBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "maintenanceMarginBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "liqFeeBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "minDivergenceBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "accuracyBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "baseBondBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "maxBondBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "maxBondDivergenceBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "disputeWindow",
        "type": "uint64",
        "internalType": "uint64"
      },
      {
        "name": "bondFloor",
        "type": "uint96",
        "internalType": "uint96"
      },
      {
        "name": "depthFactor",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "minQuoteDepth",
        "type": "uint96",
        "internalType": "uint96"
      },
      {
        "name": "twapWindow",
        "type": "uint32",
        "internalType": "uint32"
      },
      {
        "name": "maxUndisputedMoveBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "undisputedForfeitBps",
        "type": "uint16",
        "internalType": "uint16"
      },
      {
        "name": "challengeCooldown",
        "type": "uint32",
        "internalType": "uint32"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "requiredBond",
    "inputs": [
      {
        "name": "claimWad",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [
      {
        "name": "",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "resolveUndisputed",
    "inputs": [],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "resolveWithVote",
    "inputs": [],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "resolver",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "contract IResolver"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "status",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "uint8",
        "internalType": "enum Market.Status"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "token",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "contract IERC20"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "tvl",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "vamm",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "contract Vamm"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "vault",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "contract Vault"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "withdraw",
    "inputs": [
      {
        "name": "amount",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "event",
    "name": "ChallengeDisputed",
    "inputs": [
      {
        "name": "challengeId",
        "type": "uint256",
        "indexed": true,
        "internalType": "uint256"
      },
      {
        "name": "disputer",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "voteId",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "ChallengeFiled",
    "inputs": [
      {
        "name": "challengeId",
        "type": "uint256",
        "indexed": true,
        "internalType": "uint256"
      },
      {
        "name": "challenger",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "claimWad",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      },
      {
        "name": "priceAtFile",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      },
      {
        "name": "bond",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      },
      {
        "name": "disputeCutoff",
        "type": "uint64",
        "indexed": false,
        "internalType": "uint64"
      },
      {
        "name": "isGenesis",
        "type": "bool",
        "indexed": false,
        "internalType": "bool"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "ChallengeResolved",
    "inputs": [
      {
        "name": "challengeId",
        "type": "uint256",
        "indexed": true,
        "internalType": "uint256"
      },
      {
        "name": "wasDisputed",
        "type": "bool",
        "indexed": false,
        "internalType": "bool"
      },
      {
        "name": "challengerWon",
        "type": "bool",
        "indexed": false,
        "internalType": "bool"
      },
      {
        "name": "resolvedPriceWad",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      },
      {
        "name": "payout",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "Deposited",
    "inputs": [
      {
        "name": "trader",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "amount",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "Liquidated",
    "inputs": [
      {
        "name": "trader",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "liquidator",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "pnlWad",
        "type": "int256",
        "indexed": false,
        "internalType": "int256"
      },
      {
        "name": "price",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "MarginAdded",
    "inputs": [
      {
        "name": "trader",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "amount",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "MarketWentLive",
    "inputs": [
      {
        "name": "startingPriceWad",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "PositionClosed",
    "inputs": [
      {
        "name": "trader",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "pnlWad",
        "type": "int256",
        "indexed": false,
        "internalType": "int256"
      },
      {
        "name": "price",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "PositionOpened",
    "inputs": [
      {
        "name": "trader",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "isLong",
        "type": "bool",
        "indexed": false,
        "internalType": "bool"
      },
      {
        "name": "margin",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      },
      {
        "name": "notionalWad",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      },
      {
        "name": "newBaseSize",
        "type": "int256",
        "indexed": false,
        "internalType": "int256"
      },
      {
        "name": "price",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "Withdrawn",
    "inputs": [
      {
        "name": "trader",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "amount",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "error",
    "name": "BadArgument",
    "inputs": []
  },
  {
    "type": "error",
    "name": "ChallengeActive",
    "inputs": []
  },
  {
    "type": "error",
    "name": "CooldownActive",
    "inputs": []
  },
  {
    "type": "error",
    "name": "CutoffNotPassed",
    "inputs": []
  },
  {
    "type": "error",
    "name": "CutoffPassed",
    "inputs": []
  },
  {
    "type": "error",
    "name": "DivergenceTooSmall",
    "inputs": []
  },
  {
    "type": "error",
    "name": "NoChallengeActive",
    "inputs": []
  },
  {
    "type": "error",
    "name": "NoPosition",
    "inputs": []
  },
  {
    "type": "error",
    "name": "NotGenesis",
    "inputs": []
  },
  {
    "type": "error",
    "name": "NotLiquidatable",
    "inputs": []
  },
  {
    "type": "error",
    "name": "NotLive",
    "inputs": []
  },
  {
    "type": "error",
    "name": "NotionalTooLarge",
    "inputs": []
  },
  {
    "type": "error",
    "name": "OnlyFactory",
    "inputs": []
  },
  {
    "type": "error",
    "name": "PRBMath_MulDiv_Overflow",
    "inputs": [
      {
        "name": "x",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "y",
        "type": "uint256",
        "internalType": "uint256"
      },
      {
        "name": "denominator",
        "type": "uint256",
        "internalType": "uint256"
      }
    ]
  },
  {
    "type": "error",
    "name": "PositionDirection",
    "inputs": []
  },
  {
    "type": "error",
    "name": "ReentrancyGuardReentrantCall",
    "inputs": []
  },
  {
    "type": "error",
    "name": "UnderMargined",
    "inputs": []
  },
  {
    "type": "error",
    "name": "VoteNotReady",
    "inputs": []
  }
] as const;
