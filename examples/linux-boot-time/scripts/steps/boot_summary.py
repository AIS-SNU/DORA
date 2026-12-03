def print_boot_summary(platform, cycles, clock_hz, elapsed_seconds):
    print(f"\n{platform} boot interval result")
    print(f"  Target cycles:      {cycles}")
    print(f"  Target clock (Hz):  {clock_hz:.0f}")
    print(f"  Boot time (s):      {elapsed_seconds:.9f}")
