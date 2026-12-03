`timescale 1ns / 1ps

// LPDDR6 single sub-channel interface
interface lp_phy_subch_if;
  logic cs;
  logic [3:0] ca_r, ca_f;
  logic [47:0] write_dq, read_dq;

  modport controller (
    output cs, ca_r, ca_f, write_dq,
    input read_dq
  );
  modport memory (
    input cs, ca_r, ca_f, write_dq,
    output read_dq
  );
endinterface

// LPDDR6 channel interface containing two sub-channels
interface lp_phy_if;
  lp_phy_subch_if subch0 ();
  lp_phy_subch_if subch1 ();
endinterface
