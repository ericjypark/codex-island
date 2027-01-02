#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CARD_TEST_DIR=$(mktemp -d)
trap 'rm -rf "$CARD_TEST_DIR"' EXIT
swiftc -parse-as-library -o "$CARD_TEST_DIR/weekly-card-tests" \
  Sources/Model/IslandProvider.swift \
  Sources/Cost/TokenEvent.swift Sources/Cost/CostUsage.swift \
  Sources/Cost/CostBucketing.swift Sources/Cost/HistoricalUsageDay.swift Sources/Cost/CostSummary.swift \
  Sources/Cost/PricingCatalog.swift Sources/Cost/Pricing.swift \
  Sources/Theme/DisplayNumber.swift Sources/Model/CurrencyStore.swift \
  Sources/Sharing/WeeklyUsageSnapshot.swift Sources/Sharing/WeeklyCardTier.swift Sources/Sharing/WeeklyCardLaunchGate.swift \
  Tests/WeeklyUsageSnapshotTests.swift
"$CARD_TEST_DIR/weekly-card-tests"
swiftc -parse-as-library -o "$CARD_TEST_DIR/year-recap-motion-tests" \
  Sources/Sharing/YearRecapMotion.swift Sources/Sharing/WeeklyCardReveal.swift Tests/YearRecapMotionTests.swift
"$CARD_TEST_DIR/year-recap-motion-tests"
swiftc -parse-as-library -o "$CARD_TEST_DIR/year-recap-landscape-tests" \
  Sources/Model/IslandProvider.swift \
  Sources/Sharing/YearRecapMotion.swift Sources/Sharing/YearRecapLandscape.swift Sources/Sharing/YearRecapLandscapeRenderer.swift \
  Tests/YearRecapLandscapeTests.swift
"$CARD_TEST_DIR/year-recap-landscape-tests"
swiftc -parse-as-library -o "$CARD_TEST_DIR/year-recap-counter-tests" \
  Sources/Sharing/YearRecapMotion.swift Sources/Sharing/YearRecapCounter.swift Tests/YearRecapCounterTests.swift
"$CARD_TEST_DIR/year-recap-counter-tests"
