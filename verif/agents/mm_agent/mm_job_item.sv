// Transacao de estimulo: um job completo C = A x B (plano, secao 6.1)
typedef enum {JOB, EXIT} mm_kind_e;
typedef enum {RANDOM, EXTREMES, ZEROS, ONES, IDENTITY, ALT_SIGN, SMALL, NEGATIVE} mm_data_mode_e;

class mm_job_item extends uvm_sequence_item;

    mm_kind_e             kind = JOB;
    rand int unsigned     m, n, k;
    rand bit [31:0]       flags;
    rand mm_data_mode_e   data_mode;
    byte                  a[][];          // M x K, int8 (preenchida no post_randomize)
    byte                  b[][];          // K x N
    bit [31:0]            addr_a = 32'h1000_1000;
    bit [31:0]            addr_b = 32'h1000_4000;
    bit [31:0]            addr_c = 32'h1000_8000;
    int unsigned          t = 4;          // T, vem do cfg (usado nas constraints)

    `uvm_object_utils_begin(mm_job_item)
        `uvm_field_enum(mm_kind_e, kind, UVM_ALL_ON)
        `uvm_field_int(m, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(n, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(k, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(flags, UVM_ALL_ON)
        `uvm_field_enum(mm_data_mode_e, data_mode, UVM_ALL_ON)
        `uvm_field_int(addr_a, UVM_ALL_ON)
        `uvm_field_int(addr_b, UVM_ALL_ON)
        `uvm_field_int(addr_c, UVM_ALL_ON)
        `uvm_field_int(t, UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
    `uvm_object_utils_end

    // Limite do hardware e do mapa da DMEM (sempre ligado)
    constraint c_dims_hw {
        m inside {[1:64]};
        n inside {[1:64]};
        k inside {[1:64]};
    }

    // Faixa padrao do aleatorio (os testes dirigidos desligam para chegar a 64)
    constraint c_dims_range {
        m inside {[1:32]};
        n inside {[1:32]};
        k inside {[1:32]};
    }

    // Favorece tile parcial, tile exato e um tile a mais
    constraint c_dims_dist {
        if (t > 2) {
            m dist {1 := 2, [2:t-1] := 2, t := 3, t+1 := 3, [t+2:32] :/ 10};
            n dist {1 := 2, [2:t-1] := 2, t := 3, t+1 := 3, [t+2:32] :/ 10};
            k dist {1 := 2, [2:t-1] := 2, t := 3, t+1 := 3, [t+2:32] :/ 10};
        } else {
            m dist {1 := 2, t := 3, t+1 := 3, [t+2:32] :/ 10};
            n dist {1 := 2, t := 3, t+1 := 3, [t+2:32] :/ 10};
            k dist {1 := 2, t := 3, t+1 := 3, [t+2:32] :/ 10};
        }
    }

    // Modos de espera do firmware: wfi, polling, wfi + disputa, disputa
    constraint c_flags {
        flags dist {F_IRQ := 6, 32'h0 := 2, (F_IRQ | F_CONTEND) := 1, F_CONTEND := 1};
    }

    constraint c_data_mode {
        data_mode dist {RANDOM := 6, EXTREMES := 1, ZEROS := 1, ONES := 1,
                        IDENTITY := 1, ALT_SIGN := 1, SMALL := 1, NEGATIVE := 1};
    }

    // Regioes da DMEM (plano 5.2)
    constraint c_mem {
        m * ((k + 3) / 4 * 4) <= 12288;
        k * ((n + 3) / 4 * 4) <= 16384;
        4 * m * n + 4 <= 32768;
    }

    constraint c_order {
        solve m, n, k before data_mode;
    }

    function new(string name = "mm_job_item");
        super.new(name);
    endfunction

    // Um valor de A ou B conforme o modo
    local function byte gen_val(int i, int j);
        case (data_mode)
            EXTREMES: return $urandom_range(1) ? 8'sd127 : -8'sd128;
            ZEROS:    return 8'sd0;
            ONES:     return 8'sd1;
            ALT_SIGN: begin
                byte v = byte'($urandom_range(127));
                return ((i + j) % 2) ? -v : v;
            end
            SMALL:    return byte'(int'($urandom_range(4)) - 2);
            NEGATIVE: return -byte'($urandom_range(127, 1));          // -127 ... -1
            default:  return byte'($urandom_range(255));      // RANDOM: -128 ... 127
        endcase
    endfunction

    function void post_randomize();
        a = new[m];
        foreach (a[i]) begin
            a[i] = new[k];
            foreach (a[i][j]) a[i][j] = gen_val(i, j);
        end
        b = new[k];
        foreach (b[i]) begin
            b[i] = new[n];
            foreach (b[i][j]) begin
                if (data_mode == IDENTITY) b[i][j] = (i == j) ? 8'sd1 : 8'sd0;   // C = A (K = N)
                else                       b[i][j] = gen_val(i, j);
            end
        end
    endfunction

    // Primeiras linhas de uma matriz int8, para o log
    static function string mat_head(const ref byte x[][], input int rows = 2, input int cols = 8);
        string s = "";
        for (int i = 0; i < x.size() && i < rows; i++) begin
            s = {s, "\n    ["};
            for (int j = 0; j < x[i].size() && j < cols; j++)
                s = {s, $sformatf(" %4d", x[i][j])};
            if (x[i].size() > cols) s = {s, " ..."};
            s = {s, " ]"};
        end
        if (x.size() > rows) s = {s, "\n    ..."};
        return s;
    endfunction

    virtual function string convert2string();
        if (kind == EXIT) return "EXIT";
        return $sformatf("job %0dx%0dx%0d (MxKxN) flags=%0h modo=%s\n  A:%s\n  B:%s",
                         m, k, n, flags, data_mode.name(), mat_head(a), mat_head(b));
    endfunction

    virtual function void do_copy(uvm_object rhs);
        mm_job_item r;
        super.do_copy(rhs);
        if (!$cast(r, rhs)) `uvm_fatal("COPY", "tipo errado em mm_job_item::do_copy")
        a = new[r.a.size()];
        foreach (r.a[i]) a[i] = r.a[i];
        b = new[r.b.size()];
        foreach (r.b[i]) b[i] = r.b[i];
    endfunction

    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        mm_job_item r;
        if (!$cast(r, rhs)) return 0;
        if (!super.do_compare(rhs, comparer)) return 0;
        if (a.size() != r.a.size() || b.size() != r.b.size()) return 0;
        foreach (a[i]) if (a[i] != r.a[i]) return 0;
        foreach (b[i]) if (b[i] != r.b[i]) return 0;
        return 1;
    endfunction

    virtual function void do_print(uvm_printer printer);
        super.do_print(printer);
        printer.print_string("A", mat_head(a));
        printer.print_string("B", mat_head(b));
    endfunction

endclass
