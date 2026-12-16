// Transacao de estimulo: um job completo C = A x B (plano, secao 6.1)
//   JOB   job normal (ou com defeito na caixa, aborto, escritas com BUSY, reset no meio)
//   EXIT  MB_EXIT: o firmware confirma e para
//   RESET reset entre jobs, com o sistema ocioso (CEN-09)
typedef enum {JOB, EXIT, RESET} mm_kind_e;
typedef enum {RANDOM, EXTREMES, ZEROS, ONES, IDENTITY, ALT_SIGN, SMALL, NEGATIVE, MIN_ALL} mm_data_mode_e;

class mm_job_item extends uvm_sequence_item;

    mm_kind_e             kind = JOB;
    rand int unsigned     m, n, k;
    rand bit [31:0]       flags;
    rand mm_data_mode_e   data_mode;
    byte                  a[][];          // M x K, int8 (preenchida no post_randomize)
    byte                  b[][];          // K x N
    rand bit [31:0]       addr_a, addr_b, addr_c;
    rand mm_inj_e         inj;            // defeito na caixa (CEN-01 a CEN-04)
    rand int unsigned     sr_delay;       // MB_SR_DELAY (F_SOFT_RESET)
    rand bit              reset_mid;      // reset no meio do job (CEN-09)
    rand int unsigned     reset_delay;    // ciclos depois de MB_STATE = RUN
    rand int unsigned     reset_len;      // ciclos com rst_n = 0
    int unsigned          t = 4;          // T, vem do cfg (usado nas constraints)

    // Tamanho em bytes de cada regiao (A, B e C + palavra-guarda)
    rand int unsigned     asz, bsz, csz;

    // O que vai para a caixa (post_randomize): igual a m/n/k/addr_* sem defeito
    bit [31:0]            mb_m, mb_n, mb_k, mb_addr_a, mb_addr_b, mb_addr_c;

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
        `uvm_field_enum(mm_inj_e, inj, UVM_ALL_ON)
        `uvm_field_int(sr_delay, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(reset_mid, UVM_ALL_ON)
        `uvm_field_int(reset_delay, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(reset_len, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(mb_m, UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(mb_n, UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(mb_k, UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(mb_addr_a, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(mb_addr_b, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(mb_addr_c, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(t, UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
    `uvm_object_utils_end

    // Limite do hardware e do requisito (sempre ligado): 1 a 64 (plano 1.3)
    constraint c_dims_hw {
        m inside {[1:64]};
        n inside {[1:64]};
        k inside {[1:64]};
    }

    // Faixa do aleatorio: o requisito inteiro, 1 a 64 (LIM-18). Os testes
    // dirigidos desligam esta constraint e a c_dims_dist.
    constraint c_dims_range {
        m inside {[1:64]};
        n inside {[1:64]};
        k inside {[1:64]};
    }

    // Favorece tile parcial, tile exato e um tile a mais
    constraint c_dims_dist {
        if (t > 2) {
            m dist {1 := 2, [2:t-1] := 2, t := 3, t+1 := 3, [t+2:64] :/ 10};
            n dist {1 := 2, [2:t-1] := 2, t := 3, t+1 := 3, [t+2:64] :/ 10};
            k dist {1 := 2, [2:t-1] := 2, t := 3, t+1 := 3, [t+2:64] :/ 10};
        } else {
            m dist {1 := 2, t := 3, t+1 := 3, [t+2:64] :/ 10};
            n dist {1 := 2, t := 3, t+1 := 3, [t+2:64] :/ 10};
            k dist {1 := 2, t := 3, t+1 := 3, [t+2:64] :/ 10};
        }
    }

    // Modos de espera do firmware: wfi, polling, wfi + disputa, disputa.
    // F_SOFT_RESET e F_BUSY_WR so nos testes que os pedem.
    constraint c_flags {
        flags dist {F_IRQ := 6, 32'h0 := 2, (F_IRQ | F_CONTEND) := 1, F_CONTEND := 1};
    }

    constraint c_data_mode {
        data_mode dist {RANDOM := 6, EXTREMES := 1, ZEROS := 1, ONES := 1,
                        IDENTITY := 1, ALT_SIGN := 1, SMALL := 1, NEGATIVE := 1, MIN_ALL := 1};
    }

    // Padrao: job sem defeito na caixa e sem reset no meio
    constraint c_inj_default { inj == INJ_NONE; }
    constraint c_reset_default { reset_mid == 0; }

    // Campos que so valem com a opcao ligada
    constraint c_ctrl_fields {
        if ((flags & F_SOFT_RESET) == 0) sr_delay == 0;
        sr_delay <= 4000;
        if (!reset_mid) { reset_delay == 0; reset_len == 0; }
        else            { reset_delay inside {[20:20000]}; reset_len inside {[20:200]}; }
    }

    // Escritas com BUSY = 1 (F_BUSY_WR) so com um job valido e longo o bastante
    // para o DMA ainda estar ocupado quando o firmware le o STATUS logo depois
    // do START. Com BUSY = 0 o segundo START seria aceito e o cenario seria outro.
    // Minimo max(T, 4): com T = 2 o job 2x2x2 fica so 49 ciclos ocupado e termina
    // entre a leitura do STATUS e as escritas do firmware (medido no T2_PP0, plano U24).
    constraint c_busy_wr {
        if (flags & F_BUSY_WR) {
            inj == INJ_NONE;
            m >= t; n >= t; k >= t;
            m >= 4; n >= 4; k >= 4;
        }
    }

    // Tamanho das regioes
    constraint c_sizes {
        asz == m * ((k + 3) / 4 * 4);
        bsz == k * ((n + 3) / 4 * 4);
        csz == 4 * m * n + 4;
    }

    // Enderecos fixos do mapa original (plano 5.2): testes dirigidos antigos
    constraint c_addr_fixed {
        addr_a == 32'h1000_1000;
        addr_b == 32'h1000_4000;
        addr_c == 32'h1000_8000;
    }

    // Enderecos validos (LIM-12): alinhados, depois da caixa, dentro da DMEM e
    // sem sobreposicao entre A, B e C + guarda (adjacencia permitida). Nada em
    // 0x4xxx_xxxx (CEN-05 fora do escopo, plano 1.3).
    constraint c_addr_valid {
        addr_a[1:0] == 0; addr_b[1:0] == 0; addr_c[1:0] == 0;
        // limite superior explicito: sem ele a soma addr + tamanho estoura 32 bits
        // e um endereco como 0xFFFF_E608 passaria no "<= DMEM_END_A" abaixo
        addr_a inside {[DATA_BASE_A : DMEM_END_A - 4]};
        addr_b inside {[DATA_BASE_A : DMEM_END_A - 4]};
        addr_c inside {[DATA_BASE_A : DMEM_END_A - 4]};
        addr_b + bsz <= DMEM_END_A;
        addr_c + csz <= DMEM_END_A;
        if (inj == INJ_SLV_A_PARTIAL) {
            // A comeca dentro da DMEM e termina fora: B e C ficam antes dela
            m >= 2;
            addr_a < DMEM_END_A - 4;
            addr_a + asz > DMEM_END_A;
            addr_b + bsz <= addr_a;
            addr_c + csz <= addr_a;
        } else {
            addr_a + asz <= DMEM_END_A;
            (addr_a + asz <= addr_b) || (addr_b + bsz <= addr_a);
            (addr_a + asz <= addr_c) || (addr_c + csz <= addr_a);
        }
        (addr_b + bsz <= addr_c) || (addr_c + csz <= addr_b);
    }

    constraint c_order {
        solve m, n, k before data_mode;
        solve m, n, k before asz, bsz, csz;
        solve asz, bsz, csz before addr_a, addr_b, addr_c;
        solve inj before addr_a;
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
            MIN_ALL:  return -8'sd128;                                // |C| = K * 2^14
            default:  return byte'($urandom_range(255));      // RANDOM: -128 ... 127
        endcase
    endfunction

    // Endereco fora da DMEM com o mesmo offset: SLVERR (prefixo 0x1, addr[27:16] != 0)
    local function bit [31:0] slv_addr(bit [31:0] base);
        return {4'h1, 12'($urandom_range(32'hFFF, 1)), base[15:0]};
    endfunction

    // Endereco sem slave no xbar: DECERR (prefixo diferente de 0x1 e de 0x4)
    local function bit [31:0] dec_addr(bit [31:0] base);
        bit [3:0] p;
        do p = 4'($urandom_range(15)); while (p == 4'h1 || p == 4'h4);
        return {p, base[27:0]};
    endfunction

    // Valores da caixa a partir dos valores reais e do defeito pedido
    function void apply_inj();
        mb_m = m; mb_n = n; mb_k = k;
        mb_addr_a = addr_a; mb_addr_b = addr_b; mb_addr_c = addr_c;
        case (inj)
            INJ_DIM0_M:     mb_m = 0;
            INJ_DIM0_N:     mb_n = 0;
            INJ_DIM0_K:     mb_k = 0;
            INJ_MISAL_A:    mb_addr_a = addr_a + $urandom_range(3, 1);
            INJ_MISAL_B:    mb_addr_b = addr_b + $urandom_range(3, 1);
            INJ_MISAL_C:    mb_addr_c = addr_c + $urandom_range(3, 1);
            INJ_SLV_A:      mb_addr_a = slv_addr(addr_a);
            INJ_SLV_B:      mb_addr_b = slv_addr(addr_b);
            INJ_DEC_A:      mb_addr_a = dec_addr(addr_a);
            INJ_DEC_B:      mb_addr_b = dec_addr(addr_b);
            INJ_SLV_C:      mb_addr_c = slv_addr(addr_c);
            INJ_DEC_C:      mb_addr_c = dec_addr(addr_c);
            INJ_DIM0_MISAL: begin mb_k = 0; mb_addr_b = addr_b + $urandom_range(3, 1); end
            INJ_READ_WRITE: begin mb_addr_a = dec_addr(addr_a); mb_addr_c = slv_addr(addr_c); end
            default: ;      // INJ_NONE e INJ_SLV_A_PARTIAL (o proprio addr_a ja sai da DMEM)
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
        apply_inj();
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
        string s;
        if (kind == EXIT)  return "EXIT";
        if (kind == RESET) return $sformatf("RESET entre jobs (%0d ciclos)", reset_len);
        s = $sformatf("job %0dx%0dx%0d (MxKxN) flags=%0h modo=%s A=%08h B=%08h C=%08h",
                      m, k, n, flags, data_mode.name(), addr_a, addr_b, addr_c);
        if (inj != INJ_NONE)
            s = {s, $sformatf(" inj=%s (caixa: %0dx%0dx%0d A=%08h B=%08h C=%08h)", inj.name(),
                              mb_m, mb_k, mb_n, mb_addr_a, mb_addr_b, mb_addr_c)};
        if (flags & F_SOFT_RESET) s = {s, $sformatf(" sr_delay=%0d", sr_delay)};
        if (reset_mid) s = {s, $sformatf(" reset_mid: atraso=%0d dur=%0d", reset_delay, reset_len)};
        return {s, $sformatf("\n  A:%s\n  B:%s", mat_head(a), mat_head(b))};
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
