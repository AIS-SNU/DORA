#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cerrno>
#include <cstring>
#include <deque>
#include <fstream>
#include <stdexcept>
#include <string>
#include <vector>

#include "Vstandalone_sim_top.h"
#include "Vstandalone_sim_top__Dpi.h"
#include "svdpi.h"
#include "verilated.h"


namespace {

using Clock = std::chrono::steady_clock;

constexpr uint64_t kDramBase = 0x80000000ULL;
constexpr uint64_t kMsipBase = 0x02000000ULL;
constexpr uint64_t kFbusAddrMax = (1ULL << 33) - 1;
constexpr uint64_t kDfiHalfPeriodPs = 1250; // 400 MHz DFI clock.

uint64_t parse_u64(const char* text) {
    char* end = nullptr;
    errno = 0;
    const uint64_t value = std::strtoull(text, &end, 0);
    if (errno || *text == '-' || end == text || *end != '\0') {
        throw std::runtime_error(std::string("bad integer: ") + text);
    }
    return value;
}

bool plusarg_flag(int argc, char** argv, const char* name) {
    const std::string key = std::string("+") + name;
    for (int i = 1; i < argc; ++i) {
        if (key == argv[i]) return true;
    }
    return false;
}

bool plusarg_u64(int argc, char** argv, const char* name, uint64_t& out) {
    const std::string key = std::string("+") + name + "=";
    bool found = false;
    for (int i = 1; i < argc; ++i) {
        if (!std::strncmp(argv[i], key.c_str(), key.size())) {
            out = parse_u64(argv[i] + key.size());
            found = true;
        }
    }
    return found;
}

bool plusarg_str(int argc, char** argv, const char* name, std::string& out) {
    const std::string key = std::string("+") + name + "=";
    bool found = false;
    for (int i = 1; i < argc; ++i) {
        if (!std::strncmp(argv[i], key.c_str(), key.size())) {
            out = argv[i] + key.size();
            found = true;
        }
    }
    return found;
}

struct Args {
    // Zero disables the cycle limit. Long RTL Linux boots are unlimited by
    // default; +max_cycles=N remains available as an optional guard.
    uint64_t max_cycles = 0;
    uint64_t reset_cycles = 100;
    uint64_t settle_cycles = 1000;
    uint64_t max_axi_wait_cycles = 2000000ULL;
    uint64_t progress_cycles = 1000000;
    uint64_t uart_div = 868;
    uint64_t sim_threads = 4;
    bool selfcheck = false;
    bool stop_after_load = false;
    bool require_linux = false;
    std::string image_path;
    std::string uart_log_path = "uart.log";
};

Args parse_args(int argc, char** argv) {
    Args args;
    plusarg_u64(argc, argv, "max_cycles", args.max_cycles);
    plusarg_u64(argc, argv, "sim_threads", args.sim_threads);
    plusarg_u64(argc, argv, "progress_cycles", args.progress_cycles);
    plusarg_str(argc, argv, "image", args.image_path);
    plusarg_str(argc, argv, "uart_log", args.uart_log_path);
    args.selfcheck = plusarg_flag(argc, argv, "selfcheck");
    args.stop_after_load = plusarg_flag(argc, argv, "stop_after_load");
    args.require_linux = plusarg_flag(argc, argv, "require_linux");
    return args;
}

std::vector<uint8_t> read_file(const std::string& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error("cannot open image " + path);
    in.seekg(0, std::ios::end);
    const std::streamoff size = in.tellg();
    if (size < 0) throw std::runtime_error("cannot determine image size");
    in.seekg(0, std::ios::beg);
    std::vector<uint8_t> data(static_cast<size_t>(size));
    if (!data.empty()) {
        in.read(reinterpret_cast<char*>(data.data()),
                static_cast<std::streamsize>(data.size()));
        if (in.gcount() != static_cast<std::streamsize>(data.size())) {
            throw std::runtime_error("short read from image");
        }
    }
    return data;
}

uint16_t le16(const std::vector<uint8_t>& data, size_t off) {
    return static_cast<uint16_t>(data.at(off)) |
           static_cast<uint16_t>(data.at(off + 1) << 8);
}

uint32_t le32(const std::vector<uint8_t>& data, size_t off) {
    uint32_t value = 0;
    for (unsigned i = 0; i < 4; ++i) value |= uint32_t(data.at(off + i)) << (8 * i);
    return value;
}

uint64_t le64(const std::vector<uint8_t>& data, size_t off) {
    uint64_t value = 0;
    for (unsigned i = 0; i < 8; ++i) value |= uint64_t(data.at(off + i)) << (8 * i);
    return value;
}

class UartDecoder {
public:
    UartDecoder(uint64_t div, bool to_stdout, const std::string& path)
        : div_(div), to_stdout_(to_stdout) {
        if (!path.empty() && path != "none" && path != "off") {
            file_ = std::fopen(path.c_str(), "wb");
            if (!file_) throw std::runtime_error("cannot open UART log " + path);
            std::setvbuf(file_, nullptr, _IONBF, 0);
        }
    }

    ~UartDecoder() {
        if (file_) std::fclose(file_);
    }

    void tick(bool txd) {
        switch (state_) {
        case State::Idle:
            if (last_ && !txd) {
                state_ = State::Start;
                countdown_ = div_ / 2;
            }
            break;
        case State::Start:
            if (countdown_) {
                --countdown_;
            } else if (!txd) {
                state_ = State::Data;
                bit_ = 0;
                value_ = 0;
                countdown_ = div_;
            } else {
                state_ = State::Idle;
            }
            break;
        case State::Data:
            if (countdown_) {
                --countdown_;
            } else {
                if (txd) value_ |= static_cast<uint8_t>(1U << bit_);
                ++bit_;
                countdown_ = div_;
                if (bit_ == 8) state_ = State::Stop;
            }
            break;
        case State::Stop:
            if (countdown_) {
                --countdown_;
            } else {
                emit(value_);
                state_ = State::Idle;
            }
            break;
        }
        last_ = txd;
    }

    const std::string& log() const { return log_; }

private:
    enum class State { Idle, Start, Data, Stop };

    void emit(uint8_t ch) {
        log_.push_back(static_cast<char>(ch));
        if (file_) std::fputc(ch, file_);
        if (to_stdout_) {
            std::fputc(ch, stdout);
            std::fflush(stdout);
        }
    }

    uint64_t div_;
    bool to_stdout_;
    FILE* file_ = nullptr;
    bool last_ = true;
    State state_ = State::Idle;
    uint64_t countdown_ = 0;
    unsigned bit_ = 0;
    uint8_t value_ = 0;
    std::string log_;
};

struct FbusEvents {
    bool aw = false;
    bool w = false;
    bool b = false;
    bool ar = false;
    bool r = false;
    uint8_t b_id = 0;
    uint8_t b_resp = 0;
    uint8_t r_id = 0;
    uint8_t r_resp = 0;
    bool r_last = false;
    uint64_t r_data = 0;
};

class Sim {
public:
    Sim(VerilatedContext* context, Vstandalone_sim_top* top,
        const Args& args)
        : context_(context), top_(top), args_(args),
          uart_(args.uart_div, false, args.uart_log_path) {
        initialize_inputs();
    }

    FbusEvents step() {
        check_limits();
        FbusEvents event;
        // Match the existing raw-PHY e2e clocks: four 400 MHz DFI cycles for
        // every 100 MHz CPU/controller cycle.  The slow positive edge is
        // aligned with a fast negative edge, as in tb_func_two_clk.vh.
        for (unsigned phase = 1; phase <= 8; ++phase) {
            if (phase == 4) event = capture_fbus();
            top_->clock_dfi = phase & 1U;
            top_->clock_uncore = (phase >= 4 && phase < 8) ? 1 : 0;
            top_->eval();
            context_->timeInc(kDfiHalfPeriodPs);
        }
        uart_.tick(top_->uart_0_txd != 0);
        ++cycle_;
        if (!top_->reset_io && top_->rocket_commit_valid) {
            last_commit_pc_ = top_->rocket_commit_pc;
            last_commit_cycle_ = cycle_;
            retired_instructions_ += top_->cpu_retire_count;
            commit_seen_ = true;
        }
        if (event.b) {
            if (event.b_resp != 0) {
                throw std::runtime_error("non-OKAY fbus B response");
            }
            b_responses_.push_back(event.b_id);
        }
        return event;
    }

    void reset() {
        top_->measurement_arm = 0;
        top_->reset_io = 1;
        run_cycles(args_.reset_cycles);
        top_->reset_io = 0;
        run_cycles(args_.settle_cycles);
    }

    void run_cycles(uint64_t cycles) {
        for (uint64_t i = 0; i < cycles; ++i) {
            step();
            observe_edges();
            if (args_.progress_cycles && cycle_ % args_.progress_cycles == 0) {
                print_progress();
            }
        }
    }

    void check_parked() const {
        if (!top_->hart0_wfi || boot_start_seen_ || top_->gpio_done) {
            throw std::runtime_error("hart 0 must be parked in boot-ROM WFI before MSIP");
        }
    }

    void run_until_done() {
        while (!done_seen_) {
            step();
            observe_edges();
            if (args_.progress_cycles && cycle_ % args_.progress_cycles == 0) {
                print_progress();
            }
        }
    }

    void wake_hart0() {
        check_parked();
        top_->measurement_arm = 1;
        std::printf("[HOST] armed; writing hart 0 MSIP at cycle %llu\n",
                    static_cast<unsigned long long>(cycle_));
        // One 64-bit fbus beat with the low four byte lanes enabled, as in
        // the original QDMA boot harness's 32-bit CLINT software interrupt.
        fbus_aw(2, kMsipBase, 0, 3);
        fbus_w(1, 0x0f, true);
        fbus_wait_b(2);
    }

    void direct_preload_bytes(uint64_t addr, const uint8_t* data, size_t len) {
        if (!len) return;
        ensure_fbus_addr(addr);
        ensure_fbus_addr(addr + len - 1);

        size_t done = 0;
        while (done < len) {
            const uint64_t byte_addr = addr + done;
            const uint64_t word_addr = byte_addr & ~uint64_t{31};
            const unsigned first_lane = static_cast<unsigned>(byte_addr - word_addr);
            const size_t count = std::min<size_t>(32 - first_lane, len - done);
            std::array<uint8_t, 32> word{};
            uint32_t byte_mask = 0;
            for (size_t i = 0; i < count; ++i) {
                const unsigned lane = first_lane + static_cast<unsigned>(i);
                word[lane] = data[done + i];
                byte_mask |= uint32_t{1} << lane;
            }

            std::array<uint64_t, 4> chunks{};
            for (unsigned chunk = 0; chunk < chunks.size(); ++chunk) {
                for (unsigned lane = 0; lane < 8; ++lane) {
                    chunks[chunk] |= uint64_t{word[chunk * 8 + lane]} << (8 * lane);
                }
            }

            // Each stack has one raw-DFI model for each adjacent bank pair.
            const unsigned stack = (word_addr >> 6) & 1;
            const unsigned handler = ((word_addr >> 15) & 1) * 4 +
                                     ((word_addr >> 5) & 1) * 2 +
                                     ((word_addr >> 14) & 1);
            svSetScope(preload_scopes_[stack][handler]);
            standalone_preload_word(word_addr, chunks[0], chunks[1], chunks[2],
                                    chunks[3], byte_mask);

            done += count;
        }
    }

    std::vector<uint8_t> fbus_read_bytes(uint64_t addr, size_t len, uint8_t id = 1) {
        std::vector<uint8_t> out(len);
        size_t done = 0;
        while (done < len) {
            const uint64_t request = addr + done;
            ensure_fbus_addr(request);
            const uint64_t first = request & ~7ULL;
            const uint64_t boundary = ((first >> 12) + 1ULL) << 12;
            const uint64_t beats_4k = std::max<uint64_t>(1, (boundary - first) / 8);
            const uint64_t beats_need = ((request - first) + (len - done) + 7) / 8;
            const size_t beats = static_cast<size_t>(
                std::min<uint64_t>(256, std::min(beats_4k, beats_need)));
            const uint64_t covered_end = first + beats * 8ULL;
            const uint64_t chunk_end = std::min<uint64_t>(addr + len, covered_end);
            const size_t chunk = static_cast<size_t>(chunk_end - request);

            fbus_ar(id, first, static_cast<uint8_t>(beats - 1), 3);
            for (size_t beat = 0; beat < beats; ++beat) {
                const FbusEvents ev = fbus_wait_r(id);
                const uint64_t beat_addr = first + beat * 8ULL;
                for (unsigned lane = 0; lane < 8; ++lane) {
                    const uint64_t byte_addr = beat_addr + lane;
                    if (byte_addr >= request && byte_addr < chunk_end) {
                        const size_t dst = done + static_cast<size_t>(byte_addr - request);
                        out[dst] = static_cast<uint8_t>(ev.r_data >> (8 * lane));
                    }
                }
                if ((beat + 1 == beats) != ev.r_last) {
                    throw std::runtime_error("fbus RLAST mismatch");
                }
            }
            done += chunk;
        }
        return out;
    }

    void write_and_check(uint64_t addr, const uint8_t* data, size_t len,
                         const char* label) {
        direct_preload_bytes(addr, data, len);
        if (!args_.selfcheck || !len) return;
        // Sample every bank, pseudo-channel and stack in the first 64 KiB
        // plus the last cache line of each segment. All reads go through BOOM
        // fbus, the controller, the LPDDR6 frontend and the raw DFI backend.
        for (size_t off = 0; off < len && off < 65536; off += 8192) {
            check_region(addr + off, data + off, std::min<size_t>(256, len - off), label);
        }
        const size_t tail = std::min<size_t>(64, len);
        check_region(addr + len - tail, data + len - tail, tail, label);
    }

    void check_region(uint64_t addr, const uint8_t* data, size_t len, const char* label) {
        const auto got = fbus_read_bytes(addr, len);
        for (size_t i = 0; i < len; ++i) {
            if (got[i] != data[i]) {
                char message[256];
                std::snprintf(message, sizeof(message),
                              "%s selfcheck failed at 0x%llx: expected %02x got %02x",
                              label,
                              static_cast<unsigned long long>(addr + i),
                              unsigned(data[i]), unsigned(got[i]));
                throw std::runtime_error(message);
            }
        }
    }

    void zero_and_check(uint64_t addr, uint64_t len, const char* label) {
        std::array<uint8_t, 4096> zeros{};
        uint64_t done = 0;
        while (done < len) {
            const size_t n = static_cast<size_t>(
                std::min<uint64_t>(zeros.size(), len - done));
            write_and_check(addr + done, zeros.data(), n, label);
            done += n;
        }
    }

    uint64_t boot_start_cycle() const { return boot_start_cycle_; }
    uint64_t done_cycle() const { return done_cycle_; }
    double boot_start_to_done_wall_seconds() const {
        if (!boot_start_seen_ || !done_seen_) return 0.0;
        return std::chrono::duration<double>(done_wall_ - boot_start_wall_).count();
    }
    const std::string& uart_log() const { return uart_.log(); }

    void reset_progress_rate_window() {
        rate_start_cycle_ = cycle_;
        rate_last_cycle_ = cycle_;
        rate_start_wall_ = Clock::now();
        rate_last_wall_ = rate_start_wall_;
    }

private:
    void initialize_inputs() {
        top_->clock_uncore = 0;
        top_->clock_dfi = 0;
        top_->reset_io = 1;
        top_->measurement_arm = 0;
        top_->axi4_fbus_0_bits_aw_valid = 0;
        top_->axi4_fbus_0_bits_aw_bits_id = 0;
        top_->axi4_fbus_0_bits_aw_bits_addr = 0;
        top_->axi4_fbus_0_bits_aw_bits_len = 0;
        top_->axi4_fbus_0_bits_aw_bits_size = 3;
        top_->axi4_fbus_0_bits_aw_bits_burst = 1;
        top_->axi4_fbus_0_bits_aw_bits_lock = 0;
        top_->axi4_fbus_0_bits_aw_bits_cache = 3;
        top_->axi4_fbus_0_bits_aw_bits_prot = 0;
        top_->axi4_fbus_0_bits_aw_bits_qos = 0;
        top_->axi4_fbus_0_bits_w_valid = 0;
        top_->axi4_fbus_0_bits_w_bits_data = 0;
        top_->axi4_fbus_0_bits_w_bits_strb = 0;
        top_->axi4_fbus_0_bits_w_bits_last = 0;
        top_->axi4_fbus_0_bits_b_ready = 1;
        top_->axi4_fbus_0_bits_ar_valid = 0;
        top_->axi4_fbus_0_bits_ar_bits_id = 0;
        top_->axi4_fbus_0_bits_ar_bits_addr = 0;
        top_->axi4_fbus_0_bits_ar_bits_len = 0;
        top_->axi4_fbus_0_bits_ar_bits_size = 3;
        top_->axi4_fbus_0_bits_ar_bits_burst = 1;
        top_->axi4_fbus_0_bits_ar_bits_lock = 0;
        top_->axi4_fbus_0_bits_ar_bits_cache = 3;
        top_->axi4_fbus_0_bits_ar_bits_prot = 0;
        top_->axi4_fbus_0_bits_ar_bits_qos = 0;
        top_->axi4_fbus_0_bits_r_ready = 1;
        top_->eval();

        for (unsigned stack = 0; stack < 2; ++stack) {
            for (unsigned ch = 0; ch < 8; ++ch) {
                char name[128];
                std::snprintf(name, sizeof(name),
                              "TOP.standalone_sim_top.u_stack%u.g_handler[%u].u_dfi", stack, ch);
                preload_scopes_[stack][ch] = svGetScopeFromName(name);
                if (!preload_scopes_[stack][ch]) {
                    throw std::runtime_error(std::string("missing raw-DFI scope ") + name);
                }
            }
        }
    }

    FbusEvents capture_fbus() const {
        FbusEvents ev;
        ev.aw = top_->axi4_fbus_0_bits_aw_valid && top_->axi4_fbus_0_bits_aw_ready;
        ev.w = top_->axi4_fbus_0_bits_w_valid && top_->axi4_fbus_0_bits_w_ready;
        ev.b = top_->axi4_fbus_0_bits_b_valid && top_->axi4_fbus_0_bits_b_ready;
        ev.ar = top_->axi4_fbus_0_bits_ar_valid && top_->axi4_fbus_0_bits_ar_ready;
        ev.r = top_->axi4_fbus_0_bits_r_valid && top_->axi4_fbus_0_bits_r_ready;
        if (ev.b) {
            ev.b_id = top_->axi4_fbus_0_bits_b_bits_id;
            ev.b_resp = top_->axi4_fbus_0_bits_b_bits_resp;
        }
        if (ev.r) {
            ev.r_id = top_->axi4_fbus_0_bits_r_bits_id;
            ev.r_resp = top_->axi4_fbus_0_bits_r_bits_resp;
            ev.r_last = top_->axi4_fbus_0_bits_r_bits_last;
            ev.r_data = top_->axi4_fbus_0_bits_r_bits_data;
        }
        return ev;
    }

    void observe_edges() {
        if (top_->reset_io) return;
        if (top_->hart0_wfi) wfi_entered_ = true;
        if (!top_->hart0_wfi && wfi_entered_ && !wfi_exit_cycle_) wfi_exit_cycle_ = cycle_;
        // The packaged path samples WFI in BoomTile, the interrupt crossing
        // source and ChipTop. Observe its actual pin and catch wiring regressions.
        if (wfi_exit_cycle_ && !boot_start_seen_) {
            const bool expected_start = cycle_ - wfi_exit_cycle_ >= 3;
            if (bool(top_->rocket_boot_start) != expected_start) {
                throw std::runtime_error("exported boot start disagrees with hart 0 WFI pipeline");
            }
        }
        if (!boot_start_seen_ && top_->rocket_boot_start) {
            if (!top_->measurement_arm || !wfi_exit_cycle_) {
                throw std::runtime_error("start pin rose before armed hart 0 WFI exit");
            }
            boot_start_wall_ = Clock::now();
            std::printf("[MEASURE] hart 0 CSR WFI exit at cycle %llu; exported pin delay %llu cycles\n",
                        static_cast<unsigned long long>(wfi_exit_cycle_),
                        static_cast<unsigned long long>(cycle_ - wfi_exit_cycle_));
            boot_start_seen_ = true;
            boot_start_cycle_ = cycle_;
            std::printf("[MEASURE] rocket_boot_start rose (initial WFI exited) at cycle %llu\n",
                        static_cast<unsigned long long>(cycle_));
        }
        if (!done_seen_ && top_->gpio_done) {
            if (!boot_start_seen_ || boot_start_cycle_ >= cycle_) {
                throw std::runtime_error("GPIO0 rose before a valid boot start");
            }
            done_seen_ = true;
            done_cycle_ = cycle_;
            done_wall_ = Clock::now();
            std::printf("\n[MEASURE] GPIO0 DONE rose at cycle %llu (output-enable=%u)\n",
                        static_cast<unsigned long long>(cycle_),
                        unsigned(top_->gpio_done_oe));
        }
    }

    void print_progress() {
        const auto now = Clock::now();
        const double interval_wall =
            std::chrono::duration<double>(now - rate_last_wall_).count();
        const double overall_wall =
            std::chrono::duration<double>(now - rate_start_wall_).count();
        const double interval_cps = interval_wall > 0.0
            ? double(cycle_ - rate_last_cycle_) / interval_wall : 0.0;
        const double overall_cps = overall_wall > 0.0
            ? double(cycle_ - rate_start_cycle_) / overall_wall : 0.0;
        if (commit_seen_) {
            std::printf(
                "[SIM] progress cycles=%llu uart_bytes=%llu boot_start=%s done=%s "
                "last_commit_pc=0x%010llx pc_age=%llu retired=%llu "
                "interval_cps=%.1f overall_cps=%.1f\n",
                static_cast<unsigned long long>(cycle_),
                static_cast<unsigned long long>(uart_.log().size()),
                boot_start_seen_ ? "yes" : "no",
                done_seen_ ? "yes" : "no",
                static_cast<unsigned long long>(last_commit_pc_),
                static_cast<unsigned long long>(cycle_ - last_commit_cycle_),
                static_cast<unsigned long long>(retired_instructions_),
                interval_cps, overall_cps);
        } else {
            std::printf(
                "[SIM] progress cycles=%llu uart_bytes=%llu boot_start=%s done=%s "
                "last_commit_pc=none retired=0 interval_cps=%.1f overall_cps=%.1f\n",
                static_cast<unsigned long long>(cycle_),
                static_cast<unsigned long long>(uart_.log().size()),
                boot_start_seen_ ? "yes" : "no",
                done_seen_ ? "yes" : "no", interval_cps, overall_cps);
        }
        rate_last_cycle_ = cycle_;
        rate_last_wall_ = now;
    }

    void check_limits() const {
        if (context_->gotFinish()) throw std::runtime_error("RTL called $finish");
        if (args_.max_cycles != 0 && cycle_ >= args_.max_cycles) {
            throw std::runtime_error("simulation cycle limit reached before DONE");
        }
    }

    void ensure_fbus_addr(uint64_t addr) const {
        if (addr > kFbusAddrMax) {
            char message[128];
            std::snprintf(message, sizeof(message), "fbus address out of range: 0x%llx",
                          static_cast<unsigned long long>(addr));
            throw std::runtime_error(message);
        }
    }

    void fbus_aw(uint8_t id, uint64_t addr, uint8_t len, uint8_t size) {
        ensure_fbus_addr(addr);
        top_->axi4_fbus_0_bits_aw_bits_id = id;
        top_->axi4_fbus_0_bits_aw_bits_addr = addr;
        top_->axi4_fbus_0_bits_aw_bits_len = len;
        top_->axi4_fbus_0_bits_aw_bits_size = size;
        top_->axi4_fbus_0_bits_aw_bits_burst = 1;
        top_->axi4_fbus_0_bits_aw_valid = 1;
        for (uint64_t wait = 0; wait < args_.max_axi_wait_cycles; ++wait) {
            const FbusEvents ev = step();
            observe_edges();
            if (ev.aw) {
                top_->axi4_fbus_0_bits_aw_valid = 0;
                return;
            }
        }
        throw std::runtime_error("timeout waiting for fbus AWREADY");
    }

    void fbus_w(uint64_t data, uint8_t strb, bool last) {
        top_->axi4_fbus_0_bits_w_bits_data = data;
        top_->axi4_fbus_0_bits_w_bits_strb = strb;
        top_->axi4_fbus_0_bits_w_bits_last = last;
        top_->axi4_fbus_0_bits_w_valid = 1;
        for (uint64_t wait = 0; wait < args_.max_axi_wait_cycles; ++wait) {
            const FbusEvents ev = step();
            observe_edges();
            if (ev.w) {
                top_->axi4_fbus_0_bits_w_valid = 0;
                top_->axi4_fbus_0_bits_w_bits_last = 0;
                return;
            }
        }
        throw std::runtime_error("timeout waiting for fbus WREADY");
    }

    void fbus_wait_b(uint8_t expected_id) {
        for (uint64_t wait = 0; wait < args_.max_axi_wait_cycles; ++wait) {
            if (!b_responses_.empty()) {
                const uint8_t response_id = b_responses_.front();
                b_responses_.pop_front();
                if (response_id != expected_id) {
                    throw std::runtime_error("bad fbus B response");
                }
                return;
            }
            step();
            observe_edges();
        }
        throw std::runtime_error("timeout waiting for fbus BVALID");
    }

    void fbus_ar(uint8_t id, uint64_t addr, uint8_t len, uint8_t size) {
        ensure_fbus_addr(addr);
        top_->axi4_fbus_0_bits_ar_bits_id = id;
        top_->axi4_fbus_0_bits_ar_bits_addr = addr;
        top_->axi4_fbus_0_bits_ar_bits_len = len;
        top_->axi4_fbus_0_bits_ar_bits_size = size;
        top_->axi4_fbus_0_bits_ar_bits_burst = 1;
        top_->axi4_fbus_0_bits_ar_valid = 1;
        for (uint64_t wait = 0; wait < args_.max_axi_wait_cycles; ++wait) {
            const FbusEvents ev = step();
            observe_edges();
            if (ev.ar) {
                top_->axi4_fbus_0_bits_ar_valid = 0;
                return;
            }
        }
        throw std::runtime_error("timeout waiting for fbus ARREADY");
    }

    FbusEvents fbus_wait_r(uint8_t expected_id) {
        for (uint64_t wait = 0; wait < args_.max_axi_wait_cycles; ++wait) {
            const FbusEvents ev = step();
            observe_edges();
            if (ev.r) {
                if (ev.r_id != expected_id || ev.r_resp != 0) {
                    throw std::runtime_error("bad fbus R response");
                }
                return ev;
            }
        }
        throw std::runtime_error("timeout waiting for fbus RVALID");
    }

    VerilatedContext* context_;
    Vstandalone_sim_top* top_;

    const Args& args_;
    UartDecoder uart_;
    uint64_t cycle_ = 0;
    bool boot_start_seen_ = false;
    bool done_seen_ = false;
    uint64_t boot_start_cycle_ = 0;
    uint64_t done_cycle_ = 0;
    Clock::time_point boot_start_wall_{};
    Clock::time_point done_wall_{};
    std::deque<uint8_t> b_responses_;
    svScope preload_scopes_[2][8]{};
    bool wfi_entered_ = false;
    uint64_t wfi_exit_cycle_ = 0;
    bool commit_seen_ = false;
    uint64_t last_commit_pc_ = 0;
    uint64_t last_commit_cycle_ = 0;
    uint64_t retired_instructions_ = 0;
    uint64_t rate_start_cycle_ = 0;
    uint64_t rate_last_cycle_ = 0;
    Clock::time_point rate_start_wall_ = Clock::now();
    Clock::time_point rate_last_wall_ = rate_start_wall_;
};

void load_image(Sim& sim, const Args& args) {
    const auto image = read_file(args.image_path);
    if (image.empty()) throw std::runtime_error("empty boot image");
    if (image.size() < 4 || std::memcmp(image.data(), "\x7f" "ELF", 4)) {
        if (image.size() - 1 > kFbusAddrMax - kDramBase) throw std::runtime_error("raw image exceeds DRAM");
        sim.write_and_check(kDramBase, image.data(), image.size(), "raw image");
        return;
    }
    if (image.size() < 64 || image[4] != 2 || image[5] != 1 || le16(image, 18) != 243) {
        throw std::runtime_error("expected a little-endian ELF64 RISC-V executable");
    }
    const uint64_t phoff = le64(image, 32);
    const uint16_t entsize = le16(image, 54), count = le16(image, 56);
    if (entsize < 56 || phoff > image.size() || count > (image.size() - phoff) / entsize) {
        throw std::runtime_error("invalid ELF program header table");
    }
    unsigned loaded = 0;
    for (unsigned i = 0; i < count; ++i) {
        const size_t off = phoff + uint64_t(i) * entsize;
        if (le32(image, off) != 1) continue;
        const uint64_t file_off = le64(image, off + 8), addr = le64(image, off + 24);
        const uint64_t filesz = le64(image, off + 32), memsz = le64(image, off + 40);
        if (!memsz && !filesz) continue;
        if (file_off > image.size() || filesz > image.size() - file_off || filesz > memsz ||
            addr < kDramBase || addr > kFbusAddrMax || memsz - 1 > kFbusAddrMax - addr) {
            throw std::runtime_error("invalid ELF LOAD segment");
        }
        std::printf("[PRELOAD] LOAD[%u] paddr=0x%llx filesz=%llu memsz=%llu\n", i,
                    static_cast<unsigned long long>(addr), static_cast<unsigned long long>(filesz),
                    static_cast<unsigned long long>(memsz));
        sim.write_and_check(addr, image.data() + file_off, filesz, "ELF segment");
        sim.zero_and_check(addr + filesz, memsz - filesz, "ELF BSS");
        ++loaded;
    }
    if (!loaded) throw std::runtime_error("no ELF LOAD segments");
}

} // namespace

int main(int argc, char** argv) {
    std::setvbuf(stdout, nullptr, _IONBF, 0);
    try {
        const Args args = parse_args(argc, argv);
        VerilatedContext context;
        context.commandArgs(argc, argv);
        context.threads(args.sim_threads);
        Vstandalone_sim_top top(&context);
        Sim sim(&context, &top, args);
        sim.reset();
        load_image(sim, args);
        if (args.selfcheck) std::puts("[PRELOAD] host AXI sample readback passed");
        sim.check_parked();
        if (args.stop_after_load) {
            std::puts("LOAD CHECK PASSED");
        } else {
            sim.wake_hart0();
            sim.reset_progress_rate_window();
            sim.run_until_done();
            if (args.require_linux) {
                for (const char* marker : {"Linux version ", "RocketStandalone initramfs Linux",
                                           "Asserting Rocket measurement DONE on GPIO0..."}) {
                    if (sim.uart_log().find(marker) == std::string::npos) {
                        throw std::runtime_error(std::string("missing Linux UART marker: ") + marker);
                    }
                }
                std::puts("[UART] Linux kernel and initramfs completion markers observed");
            }
            std::printf("RESULT target_cycles=%llu elapsed_seconds=%.9f\n",
                        static_cast<unsigned long long>(sim.done_cycle() - sim.boot_start_cycle()),
                        sim.boot_start_to_done_wall_seconds());
        }
        top.final();
    } catch (const std::exception& error) {
        std::fprintf(stderr, "[SIM] %s\n", error.what());
        return 1;
    }
    return 0;
}
