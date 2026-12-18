(module
  (memory (export "mem") 64)

  ;; Memory map (byte offsets inside exported "mem"):
  ;;   0x00000 : pc (i32, 20-bit masked)
  ;;   0x00004 : cycles (i32)
  ;;   0x00008 : disp_ctrl (i32)
  ;;   0x0000C : disp_main (i32)
  ;;   0x00010 : disp_menu (i32)
  ;;   0x00014 : disp_menu_line (i32)
  ;;   0x00018 : disp_extra (i32)
  ;;   0x00040 : regs[0..63] (u8 nibbles; 0x00060..0x0006F = 0x20..0x2F)
  ;;   0x00080 : key_rows[0..8] (i32 bitmasks)
  ;;   0x00240 : page_table[0..255] (i32 base byte offset, -1 = unmapped)

  (func $init_mmu (export "init_mmu")
    (local $i i32)
    (local.set $i (i32.const 0))
    (block $done
      (loop $loop
        (br_if $done (i32.ge_u (local.get $i) (i32.const 256)))
        (i32.store
          (i32.add (i32.const 0x00240) (i32.shl (local.get $i) (i32.const 2)))
          (i32.const -1))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $loop)
      )
    )
  )

  (func $map_page (export "map_page") (param $page i32) (param $base i32)
    (i32.store
      (i32.add
        (i32.const 0x00240)
        (i32.shl (i32.and (local.get $page) (i32.const 255)) (i32.const 2)))
      (local.get $base))
  )

  (func $peek_nibble (export "peek_nibble") (param $addr i32) (result i32)
    (local $page i32) (local $base i32)
    (local.set $page (i32.and (i32.shr_u (local.get $addr) (i32.const 12)) (i32.const 255)))
    (local.set $base (i32.load (i32.add (i32.const 0x00240) (i32.shl (local.get $page) (i32.const 2)))))
    (if (result i32) (i32.lt_s (local.get $base) (i32.const 0))
      (then (i32.const 0))
      (else
        (i32.and
          (i32.load8_u (i32.add (local.get $base) (i32.and (local.get $addr) (i32.const 0xFFF))))
          (i32.const 0xF)))
    )
  )

  (func $step_fetch_nibble (export "step_fetch_nibble") (result i32)
    (local $pc i32) (local $nib i32) (local $cycles i32)
    (local.set $pc (i32.load (i32.const 0x00000)))
    (local.set $nib (call $peek_nibble (local.get $pc)))
    (i32.store
      (i32.const 0x00000)
      (i32.and (i32.add (local.get $pc) (i32.const 1)) (i32.const 0xFFFFF)))
    (local.set $cycles (i32.add (i32.load (i32.const 0x00004)) (i32.const 4)))
    (i32.store (i32.const 0x00004) (local.get $cycles))
    (local.get $nib)
  )

  (func $step_n (export "step_n") (param $count i32) (result i32)
    (local $i i32) (local $last i32)
    (local.set $i (i32.const 0))
    (block $done
      (loop $loop
        (br_if $done (i32.ge_s (local.get $i) (local.get $count)))
        (local.set $last (call $step_fetch_nibble))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $loop)
      )
    )
    (local.get $last)
  )

  (func $read_cycles (export "read_cycles") (result i32)
    (i32.load (i32.const 0x00004))
  )

  (func $set_key (export "set_key") (param $row i32) (param $mask i32)
    (if (i32.lt_u (local.get $row) (i32.const 9))
      (then
        (i32.store
          (i32.add (i32.const 0x00080) (i32.shl (local.get $row) (i32.const 2)))
          (local.get $mask))))
  )

  (func $set_disp_ctrl
    (export "set_disp_ctrl")
    (param $ctrl i32) (param $main i32) (param $menu i32) (param $menu_line i32) (param $extra i32)
    (local $i i32)
    (i32.store (i32.const 0x00008) (local.get $ctrl))
    (i32.store (i32.const 0x0000C) (local.get $main))
    (i32.store (i32.const 0x00010) (local.get $menu))
    (i32.store (i32.const 0x00014) (local.get $menu_line))
    (i32.store (i32.const 0x00018) (local.get $extra))

    ;; Mirror 5-nibble main address into regs[0x20..0x24] and ctrl nibble into regs[0x20]
    (i32.store8 (i32.const 0x00060) (i32.or (i32.and (local.get $main) (i32.const 0xF)) (i32.and (local.get $ctrl) (i32.const 0xF))))
    (local.set $i (i32.const 1))
    (block $done
      (loop $loop
        (br_if $done (i32.ge_u (local.get $i) (i32.const 5)))
        (i32.store8
          (i32.add (i32.const 0x00060) (local.get $i))
          (i32.and (i32.shr_u (local.get $main) (i32.shl (local.get $i) (i32.const 2))) (i32.const 0xF)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $loop)
      )
    )
  )

  (func $get_disp_regs (export "get_disp_regs") (param $index i32) (result i32)
    (i32.and
      (i32.load8_u (i32.add (i32.const 0x00060) (i32.and (local.get $index) (i32.const 15))))
      (i32.const 0xF))
  )
)