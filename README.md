# Side Quest Productivity Detour Logger

A blockchain-based productivity monitoring system built on Stacks that tracks and quantifies developer side quests, rabbit holes, and productivity detours.

## Overview

Side Quest Productivity Detour Logger is a smart contract system designed to monitor and measure how simple tasks evolve into complex multi-layered projects. It helps developers understand their productivity patterns by tracking three key metrics:

- **Yak Shave Depth**: How many nested tasks are discovered before addressing the original ticket
- **Tab Explosion Rate**: The rate at which new browser tabs are created per rabbit hole
- **Deadline Dilution**: How deadlines weaken with each additional "quick improvement"

## Features

### Yak Shave Depth Oracle
Estimates and tracks the depth of task nesting that occurs when starting a simple task. Provides insights into:
- Initial task complexity estimation
- Actual nested task depth encountered
- Prediction accuracy over time
- Historical patterns for similar task types

### Tab Explosion Rate Limiter
Monitors and optionally throttles the creation of new research/documentation tabs during development:
- Track tab creation velocity per task
- Set configurable thresholds for tab warnings
- Identify rabbit hole entry points
- Generate tab usage reports

### Deadline Dilution Index
Quantifies the impact of scope creep on project timelines:
- Original deadline tracking
- Scope change logging
- Dilution factor calculation
- Timeline impact visualization

## Smart Contracts

### yak-shave-depth-oracle
Manages task depth tracking and prediction algorithms. Stores historical data about task nesting patterns and provides estimation services for new tasks.

### tab-explosion-rate-limiter
Implements tab tracking mechanisms and throttling logic. Maintains counters for tab creation events and triggers alerts based on configurable thresholds.

### deadline-dilution-index
Calculates and stores deadline dilution metrics. Tracks original commitments, scope changes, and computes dilution factors based on project evolution.

## Technical Stack

- **Blockchain**: Stacks
- **Smart Contract Language**: Clarity
- **Development Framework**: Clarinet
- **Testing**: Clarinet test suite

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Node.js and npm (for testing)
- Git

### Installation

```bash
git clone <repository-url>
cd Side-Quest-Productivity-Detour-Logger
clarinet check
```

### Running Tests

```bash
clarinet test
```

### Deployment

Deploy to Stacks testnet:
```bash
clarinet deploy --testnet
```

Deploy to Stacks mainnet:
```bash
clarinet deploy --mainnet
```

## Usage

### Recording a Task
Start tracking a new task and its initial complexity estimate.

### Logging Nested Tasks
Record when additional tasks are discovered while working on the original task.

### Monitoring Tab Activity
Track browser tab creation during research and development phases.

### Calculating Deadline Impact
Compute how scope changes have affected original timeline commitments.

## Contract Architecture

The system uses three independent contracts that work together:

1. **yak-shave-depth-oracle**: Core task tracking and depth prediction
2. **tab-explosion-rate-limiter**: Tab activity monitoring and throttling
3. **deadline-dilution-index**: Timeline and scope change management

Each contract maintains its own state and can be interacted with independently, allowing for modular usage based on specific tracking needs.

## Data Privacy

All tracking data is stored on-chain with user-controlled access. Individual developers maintain ownership of their productivity metrics and can choose what to share publicly.

## Contributing

Contributions are welcome! Please feel free to submit pull requests or open issues for bugs and feature requests.

## License

MIT License - see LICENSE file for details

## Acknowledgments

Built with Clarity and Clarinet on the Stacks blockchain. Inspired by the universal developer experience of "just fixing this one small thing first."
