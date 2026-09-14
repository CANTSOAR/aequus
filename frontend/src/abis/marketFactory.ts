// Generated from deployments/abis/MarketFactory.json — do not edit by hand.
export const marketFactoryAbi = [
  {
    "type": "constructor",
    "inputs": [
      {
        "name": "owner_",
        "type": "address",
        "internalType": "address"
      },
      {
        "name": "token_",
        "type": "address",
        "internalType": "contract IERC20"
      },
      {
        "name": "resolver_",
        "type": "address",
        "internalType": "contract IResolver"
      },
      {
        "name": "marketDeployer_",
        "type": "address",
        "internalType": "contract MarketDeployer"
      },
      {
        "name": "poolDeployer_",
        "type": "address",
        "internalType": "contract PoolDeployer"
      },
      {
        "name": "defaultParams_",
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
        "name": "k",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "BASE_GATE",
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
    "name": "allMarkets",
    "inputs": [
      {
        "name": "",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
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
    "name": "createMarket",
    "inputs": [
      {
        "name": "assetName",
        "type": "string",
        "internalType": "string"
      },
      {
        "name": "initialPriceWad",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [
      {
        "name": "marketAddr",
        "type": "address",
        "internalType": "address"
      }
    ],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "currentGate",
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
    "name": "defaultParams",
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
    "name": "disputePoolOf",
    "inputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "address"
      }
    ],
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
    "name": "getMarkets",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address[]",
        "internalType": "address[]"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "isMarket",
    "inputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "address"
      }
    ],
    "outputs": [
      {
        "name": "",
        "type": "bool",
        "internalType": "bool"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "liveMarketCount",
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
    "name": "marketCount",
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
    "name": "marketDeployer",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "contract MarketDeployer"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "maxConcurrentChallenges",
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
    "name": "onChallengeClosed",
    "inputs": [],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "onChallengeOpened",
    "inputs": [],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "onMarketLive",
    "inputs": [],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "openChallengeCount",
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
    "name": "owner",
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
    "name": "poolDeployer",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "contract PoolDeployer"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "renounceOwnership",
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
    "name": "setChallengeCap",
    "inputs": [
      {
        "name": "k",
        "type": "uint256",
        "internalType": "uint256"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "setDefaultParams",
    "inputs": [
      {
        "name": "p",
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
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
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
    "name": "transferOwnership",
    "inputs": [
      {
        "name": "newOwner",
        "type": "address",
        "internalType": "address"
      }
    ],
    "outputs": [],
    "stateMutability": "nonpayable"
  },
  {
    "type": "function",
    "name": "vammDeployer",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "contract VammDeployer"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "function",
    "name": "vaultDeployer",
    "inputs": [],
    "outputs": [
      {
        "name": "",
        "type": "address",
        "internalType": "contract VaultDeployer"
      }
    ],
    "stateMutability": "view"
  },
  {
    "type": "event",
    "name": "ChallengeCapSet",
    "inputs": [
      {
        "name": "k",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "MarketCreated",
    "inputs": [
      {
        "name": "market",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "creator",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "disputePool",
        "type": "address",
        "indexed": false,
        "internalType": "address"
      },
      {
        "name": "assetName",
        "type": "string",
        "indexed": false,
        "internalType": "string"
      },
      {
        "name": "initialPriceWad",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      },
      {
        "name": "gatePaid",
        "type": "uint256",
        "indexed": false,
        "internalType": "uint256"
      }
    ],
    "anonymous": false
  },
  {
    "type": "event",
    "name": "OwnershipTransferred",
    "inputs": [
      {
        "name": "previousOwner",
        "type": "address",
        "indexed": true,
        "internalType": "address"
      },
      {
        "name": "newOwner",
        "type": "address",
        "indexed": true,
        "internalType": "address"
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
    "name": "ChallengeCapReached",
    "inputs": []
  },
  {
    "type": "error",
    "name": "NotAMarket",
    "inputs": []
  },
  {
    "type": "error",
    "name": "OwnableInvalidOwner",
    "inputs": [
      {
        "name": "owner",
        "type": "address",
        "internalType": "address"
      }
    ]
  },
  {
    "type": "error",
    "name": "OwnableUnauthorizedAccount",
    "inputs": [
      {
        "name": "account",
        "type": "address",
        "internalType": "address"
      }
    ]
  },
  {
    "type": "error",
    "name": "ReentrancyGuardReentrantCall",
    "inputs": []
  },
  {
    "type": "error",
    "name": "SafeERC20FailedOperation",
    "inputs": [
      {
        "name": "token",
        "type": "address",
        "internalType": "address"
      }
    ]
  }
] as const;
