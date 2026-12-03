// LPDDR6 timing parameters in cycle
// Speed bin: 10667 MT/s, BL24.  tCK = 375 ps  (CK = rate/4 = 2666.75 MHz)
// "n<X> = RU(t<X>/tCK)" below means ceil(t<X>_ps / 375), per JESD209-6.
`define WL 26
`define RL 56
`define nCCDL 10
`define nCCDS 6
`define nRRD 10
`define nRCDr 48
`define nRCDw 22
`define nRAS 54       // max(ceil(tRAS/tCK), 4) = max(ceil(20000/375), 4) = max(ceil(53.33), 4) = max(54, 4) = 54  [tRAS = 20 ns]
`define nFAW 40
`define nREFIab 10418 // ceil(tREFIab/tCK) = ceil(3906000/375) = ceil(10416.0) = 10416  [tREFIab = 3.906 us]  (file uses 10418 - verify derating margin)
`define nRFCab 1014   // ceil(tRFCab/tCK) = ceil(380000/375) = ceil(1013.33) = 1014     [tRFCab = 380 ns @ 32Gb per 2 sub-channels]
`define nAAD 8
`define nPPD 4
`define nRTP 14
`define nCAS 2        // CAS -> RD/WR column-command delay (LPDDR6 issues CAS before each column access)
`define nACU 59       // ceil(tACU/tCK) = ceil(22000/375) = ceil(58.67) = 59  [tACU = 22 ns, JESD209-6 Tables 414-415]
`define nWTP 48
`define nWTRL 32
`define nWTRS 17

// ODT / read-path parameters (feed read-to-write turnaround)
`define nWCK2DQO 6
`define nRPST 0
`define nODTLon (`WL-10)   // = 26 - 10 = 16
`define nODTon_min 4

// Configured Values
`define nBL_min 6    // BL24 minimum burst spacing (nBL_min)
`define nBL_max 12   // BL24 maximum burst spacing (nBL_max)

// Calculated Values
// Read-to-write turnaround: RL + nBL + common,
//   common = nWCK2DQO + nRPST - nODTLon - nODTon_min + 1 = 6 + 0 - 16 - 4 + 1 = -13
`define nRTW_COMMON (`nWCK2DQO + `nRPST - `nODTLon - `nODTon_min + 1)   // = -13
`define nRTWL (`RL + `nBL_max + `nRTW_COMMON)   // 56 + 12 - 13 = 55
`define nRTWS (`RL + `nBL_min + `nRTW_COMMON)   // 56 +  6 - 13 = 49
// Write-to-precharge / write-to-read transactions: WL + nBL + n{WTP,WTRL,WTRS}
`define nWTP_TRANS  (`WL + `nBL_max + `nWTP)    // 26 + 12 + 48 = 86
`define nWTRL_TRANS (`WL + `nBL_max + `nWTRL)   // 26 + 12 + 32 = 70
`define nWTRS_TRANS (`WL + `nBL_min + `nWTRS+1)   // 26 +  6 + 17 +1 = 50
// Row precharge: nACU + RU(tRP/tCK).  Per-bank tRPpb = 18 ns, all-bank tRPab = 21 ns
`define nRPpb (`nACU + 48)   // 59 + max(ceil(18000/375), 4) = 59 + max(48, 4) = 59 + 48 = 107
`define nRPab (`nACU + 56)   // 59 + max(ceil(21000/375), 4) = 59 + max(56, 4) = 59 + 56 = 115
// Row cycle: ACT->ACT (same bank) and ACT->REFab
`define nRC (`nRAS + `nRPab)   // 54 + 115 = 169

// For trace verification
`define nWCKPST 1
`define nRDS_WS_GAP_MAX (`RL + `nBL_min + `nWCKPST)  // 56 + 6 + 1 = 63
`define nWRS_WS_GAP_MAX (`WL + `nBL_min + `nWCKPST)  // 26 + 6 + 1 = 33

// PIM register region
`define PIM_ROW_ADDR 17'h1FFFF
`define PIM_MODE_COL_ADDR 6'h0
`define PIM_CHECK_COL_ADDR 6'h2
`define PIM_BG_ADDR 2'b11
`define PIM_BA_ADDR 2'b11
`define REG_BG_ADDR 2'b00
`define REG_BA_ADDR 2'b00
