## Overview

Implementation of blockchain-based monitoring system to track the survival rate of ideas from conception to execution.

## Changes

### Core Contracts

**idea-to-first-commit-latency.clar** (365 lines)
- Timestamps idea registration with block-height tracking
- Calculates latency between creative spark and first repository commit
- Supports team-based metrics aggregation
- Tracks daily and historical trend data
- Public functions for idea lifecycle management
- Read-only queries for statistics and analytics

**perfectionism-throttle-controller.clar** (501 lines)
- Monitors development cycles for shipping velocity
- Detects when polish iterations exceed configured thresholds
- Triggers alerts when shipping cadence falls below targets
- Tracks commit frequency and categorization (feature vs polish)
- Calculates velocity scores based on shipping patterns
- Manages project collaborators and permissions

### Key Features

**Idea Tracking**
- Register ideas with titles and optional team assignments
- Log first commits and automatically calculate latency
- Track idea status transitions (pending → committed → abandoned)
- User and team-based idea aggregation

**Perfectionism Detection**
- Configurable thresholds for polish iterations (max: 20)
- Velocity alerts triggered after 30 blocks without shipping
- Automatic alert resolution on successful ship events
- Severity-based alert classification (high, critical)

**Metrics & Analytics**
- Global survival rate calculation (completed/total ideas)
- Average latency across all completed ideas
- Team-specific performance metrics
- Daily aggregated statistics
- Shipping cadence and velocity scoring

### Data Structures

**Maps Implemented**
- `ideas`: Core idea registry with metadata
- `projects`: Development project tracking
- `team-metrics`: Aggregated team performance
- `velocity-metrics`: Shipping cadence data
- `perfectionism-alerts`: Threshold violation tracking
- `commit-history`: Detailed commit logs
- `shipping-events`: Release timeline data

**Constants Defined**
- Error codes for validation and authorization
- Perfectionism thresholds and limits
- Latency calculation parameters

## Testing

Both contracts pass `clarinet check` validation with 18 non-blocking warnings related to potentially unchecked data in specific code paths.

## Technical Notes

- No cross-contract calls or trait dependencies
- Pure Clarity implementation without external integrations
- Block-height used as timestamp mechanism
- Principal-based authorization model
- Optional team assignment for collaborative tracking

## Impact

This system enables teams to:
1. Quantify ideation-to-execution efficiency
2. Identify perfectionism bottlenecks early
3. Make data-driven decisions about shipping velocity
4. Balance quality with delivery cadence
5. Track performance trends over time
