// -----------------------------------------------------------------------------
// Copyright © 2026 GigaRip LLC.
//
// Licensed under the MIT License or the Apache License, Version 2.0, at your
// option. See LICENSE-MIT and LICENSE-APACHE in the repository root.
//
// SPDX-License-Identifier: MIT OR Apache-2.0
// -----------------------------------------------------------------------------

import XCTest
@testable import SN48GX

/// A tour of the calculator's features. Each program is typed on its keys and run, and the
/// result read off its screen. The answers were worked out without the calculator.
final class FeatureTests: XCTestCase {
    private static var start: (Hardware.State, Saturn.State)?

    /// A calculator that has just been started, which is done once and then copied.
    private func started() throws -> Machine {
        let rom = try XCTUnwrap(Storage.builtInROM)
        if let (hardware, processor) = Self.start {
            return Machine(Saturn(hardware: Hardware(rom: rom, state: hardware), state: processor), rom: rom)
        }
        let machine = Machine(Saturn(hardware: Hardware(rom: rom)), rom: rom)
        machine.wait(2)
        machine.press([.f])
        machine.settle()
        Self.start = (machine.processor.hardware.state, machine.processor.state)
        return machine
    }

    /// Types a program, enters it and evaluates it.
    private func run(_ program: String, limit: Double = 120, file: StaticString = #filePath, line: UInt = #line) throws -> Machine {
        let machine = try started()
        machine.press(Machine.keys(for: "«" + program))
        machine.settle()
        machine.press([.enter])
        machine.settle()
        machine.press([.eval])
        XCTAssertTrue(machine.settle(limit: limit), "\(program) is still running.", file: file, line: line)
        XCTAssertNil(machine.processor.unknownInstruction, program, file: file, line: line)
        return machine
    }

    private func check(_ jobs: [(String, String)], file: StaticString = #filePath, line: UInt = #line) throws {
        for (program, expected) in jobs {
            XCTAssertEqual(try run(program, file: file, line: line).levelOne, expected, program, file: file, line: line)
        }
    }

    private func steps(_ machine: Machine, _ keys: [Key]) {
        for key in keys {
            machine.press([key])
            machine.settle()
        }
    }

    // MARK: - Calculating

    func testNumbers() throws {
        try check([
            ("7 22 /", ".318181818182"),
            ("2 √", "1.41421356237"),
            ("2 100 ^", "1.26765060023E30"),
            ("2 -3 ^", ".125"),
            ("17 5 MOD", "2"),
            ("-17 5 MOD", "3"),
            ("20 FACT", "2.43290200818E18"),
            ("253 FACT", "5.17346099264E499"),
            (".5 FACT", ".886226925453"),
            ("10 3 COMB", "120"),
            ("10 3 PERM", "720"),
            ("3.7 FLOOR", "3"),
            ("-3.7 FLOOR", "-4"),
            ("3.2 CEIL", "4"),
            ("-3.7 IP", "-3"),
            ("-3.75 FP", "-.75"),
            ("12345.678 MANT", "1.2345678"),
            ("12345.678 XPON", "4"),
            ("3.14159 2 RND", "3.14"),
            ("3.14159 3 TRNC", "3.141"),
            ("200 15 %", "30"),
            ("80 100 %CH", "25"),
            ("80 20 %T", "25"),
            ("3 7 MAX", "7"),
            ("3 7 MIN", "3"),
            ("-5 SIGN", "-1"),
            ("-5 ABS", "5"),
            ("8 INV", ".125"),
            ("12 SQ", "144"),
            ("27 3 XROOT", "3"),
            (".333333333333 →Q", "'1/3'"),
            ("2.5 →Q", "'5/2'"),
            ("π →NUM", "3.14159265359"),
            ("'e' →NUM", "2.71828182846"),
            ("1 3 / π * →NUM 6 FIX →Qπ", "'1/3*π'"),
            ("1.5 →HMS", "1.3"),
            ("1.3 HMS→", "1.5"),
            ("1.4 1.3 HMS+", "3.1"),
            ("3.1 1.4 HMS-", "1.3"),
            ("180 D→R", "3.14159265359"),
            ("1 R→D", "57.2957795131"),
        ])
    }

    func testLogsAndTrigonometry() throws {
        try check([
            ("10 LN", "2.30258509299"),
            ("2 LOG", ".301029995664"),
            ("3 EXP", "20.0855369232"),
            ("2.5 ALOG", "316.227766017"),
            (".00001 LNP1", "9.99995000033E-6"),
            (".00001 EXPM", "1.00000500002E-5"),
            ("25 SIN", ".422618261741"),
            ("25 COS", ".906307787037"),
            ("25 TAN", ".466307658155"),
            (".3 ASIN", "17.4576031237"),
            (".3 ACOS", "72.5423968763"),
            ("3 ATAN", "71.5650511771"),
            ("RAD 1 SIN", ".841470984808"),
            ("RAD 3.14159265359 SIN", "-2.06761537357E-13"),
            ("GRAD 50 SIN", ".707106781187"),
            ("RAD 2 TAN", "-2.18503986326"),
            ("1.5 SINH", "2.12927945509"),
            ("1.5 COSH", "2.35240961524"),
            ("1.5 TANH", ".905148253645"),
            ("1.5 ASINH", "1.19476321729"),
            ("1.5 ACOSH", ".962423650119"),
            (".5 ATANH", ".549306144334"),
        ])
    }

    func testDisplayFormats() throws {
        try check([
            ("2 3 / 4 FIX", "0.6667"),
            ("12345.678 3 SCI", "1.235E4"),
            ("12345.678 3 ENG", "12.35E3"),
            ("1234567.891 2 FIX", "1,234,567.89"),
            ("2 3 / 4 FIX STD", ".666666666667"),
            ("-51 SF 2.5", "2,5"),
        ])
    }

    func testComplexNumbers() throws {
        try check([
            ("-1 √", "(0,1)"),
            ("(1,2) (3,4) *", "(-5,10)"),
            ("(1,2) (3,4) /", "(.44,.08)"),
            ("(3,4) ABS", "5"),
            ("(1,1) ARG", "45"),
            ("3 4 R→C", "(3,4)"),
            ("(3,4) CONJ", "(3,-4)"),
            ("(3,4) IM", "4"),
            ("(1,2) EXP 3 RND", "(-1.131,2.472)"),
            ("(1,2) LN IM", "1.10714871779"),
            ("(1,2) SIN RE", "3.16577851322"),
            ("-8 1 3 / ^ RE", "1"),
        ])
    }

    func testOtherBases() throws {
        try check([
            ("HEX #FFh #1h +", "# 100h"),
            ("HEX #F0h #3Ch AND", "# 30h"),
            ("HEX #F0h #3Ch OR", "# FCh"),
            ("HEX #F0h #3Ch XOR", "# CCh"),
            ("HEX 16 STWS #F0h NOT", "# FF0Fh"),
            ("BIN 10 R→B", "# 1010b"),
            ("OCT 100 R→B", "# 144o"),
            ("DEC #FFh", "# 255d"),
            ("#FFh B→R", "255"),
            ("HEX 8 STWS #81h RL", "# 3h"),
            ("HEX 8 STWS #81h RR", "# C0h"),
            ("HEX 8 STWS #81h SL", "# 2h"),
            ("HEX 8 STWS #81h SR", "# 40h"),
            ("HEX 8 STWS #81h ASR", "# C0h"),
            ("HEX 16 STWS #1234h RLB", "# 3412h"),
            ("HEX 16 STWS #1h #2h -", "# FFFFh"),
            ("HEX #100h #7h *", "# 700h"),
            ("HEX #100h #7h /", "# 24h"),
            ("HEX #BEEFCAFEh 1 -", "# BEEFCAFDh"),
            ("RCWS", "64"),
        ])
    }

    func testUnits() throws {
        try check([
            ("1_mi 1_km CONVERT", "1.609344_km"),
            ("5_m 3_s /", "1.66666666667_m/s"),
            ("1_ft 1_in +", "13_in"),
            ("100_°C 1_°F CONVERT", "212_°F"),
            ("1_N UBASE", "1_kg*m/s^2"),
            ("1_W 1_N UFACT", "1_N*m/s"),
            ("1_atm 1_psi CONVERT", "14.6959487755_psi"),
            ("12_V UVAL", "12"),
            ("3_cm 2 ^", "9_cm^2"),
            ("1_gal 1_l CONVERT", "3.785411784_l"),
            ("60_mph 1_m/s CONVERT", "26.8224_m/s"),
            ("1_eV 1_J CONVERT", "1.60217733E-19_J"),
        ])
    }

    func testConstants() throws {
        try check([
            ("'c' CONST", "299792458_m/s"),
            ("'NA' CONST", "6.0221367E23_1/gmol"),
            ("'g' CONST", "9.80665_m/s^2"),
            ("'h' CONST", "6.6260755E-34_J*s"),
            ("100_°C 0_°C TDELTA", "100_°C"),
        ])
    }

    func testLists() throws {
        try check([
            ("{3 1 2} SORT", "{ 1 2 3 }"),
            ("{3 1 2} REVLIST", "{ 2 1 3 }"),
            ("{1 2 3 4} ΣLIST", "10"),
            ("{1 2 3 4} ΠLIST", "24"),
            ("{1 4 9 16} ΔLIST", "{ 3 5 7 }"),
            ("{1 2 3} {4 5 6} ADD", "{ 5 7 9 }"),
            ("{1 2} {3 4} +", "{ 1 2 3 4 }"),
            ("{1 2 3} 2 *", "{ 2 4 6 }"),
            ("{1 2 3} 1 « SQ » DOLIST", "{ 1 4 9 }"),
            ("{1 2 3 4} 2 « * » DOSUBS", "{ 2 6 12 }"),
            ("{1 2 3 4} « + » STREAM", "10"),
            ("'X^2' 'X' 1 4 1 SEQ", "{ 1 4 9 16 }"),
            ("{A B C} HEAD", "'A'"),
            ("{A B C} TAIL", "{ B C }"),
            ("{7 8 9} 8 POS", "2"),
            ("{7 8 9} 2 GET", "8"),
            ("{7 8 9} 2 5 PUT", "{ 7 5 9 }"),
            ("{7 8 9} 2 3 SUB", "{ 8 9 }"),
            ("{7 8 9} SIZE", "3"),
            ("{7 8 9} OBJ→", "3"),
            ("1 2 3 3 →LIST", "{ 1 2 3 }"),
            ("{1 2 3 4} 2 {9} REPL", "{ 1 9 3 4 }"),
        ])
    }

    func testText() throws {
        try check([
            (#""HELLO" " THERE" +"#, #""HELLO THERE""#),
            (#""HELLO" SIZE"#, "5"),
            (#""HELLO" 2 4 SUB"#, #""ELL""#),
            (#""HELLO" "L" POS"#, "3"),
            (#""A" NUM"#, "65"),
            ("66 CHR", #""B""#),
            (#""1 2 +" OBJ→"#, "3"),
            ("3.5 →STR", #""3.5""#),
            (#""HELLO" 2 "IPP" REPL"#, #""HIPPO""#),
            (#""abc" "abd" <"#, "1"),
            ("{1 2} →STR SIZE", "7"),
        ])
    }

    func testMatrices() throws {
        try check([
            ("[[1 2][3 4]] DET", "-2"),
            ("[[2 0][0 4]] INV", "[[ .5 0 ] [ 0 .25 ]]"),
            ("[[1 2][3 4]] [[5 6][7 8]] *", "[[ 19 22 ] [ 43 50 ]]"),
            ("[1 2 3] [4 5 6] DOT", "32"),
            ("[1 2 3] [4 5 6] CROSS", "[ -3 6 -3 ]"),
            ("[3 4] ABS", "5"),
            ("[5 11] [[1 2][3 4]] /", "[ 1 2 ]"),
            ("[[1 2][3 4]] TRN", "[[ 1 3 ] [ 2 4 ]]"),
            ("3 IDN DET", "1"),
            ("[[1 2][3 4]] TRACE", "5"),
            ("[[1 2][2 4]] RANK", "1"),
            ("[[1 2][3 4]] RREF 9 RND", "[[ 1 0 ] [ 0 1 ]]"),
            ("[[2 1][1 2]] EGVL 9 RND", "[ 3 1 ]"),
            ("[[3 0][0 4]] SVL", "[ 4 3 ]"),
            ("[[1 2][3 4]] RNRM", "7"),
            ("[[1 2][3 4]] CNRM", "6"),
            ("[[1 2][3 4]] ABS", "5.47722557505"),
            ("{2 2} 7 CON", "[[ 7 7 ] [ 7 7 ]]"),
            ("[6 5 5 8] [[1 1][1 2][1 3][1 4]] LSQ 9 RND", "[ 4.5 .6 ]"),
            ("[1 0 0 0] FFT", "[ 1 1 1 1 ]"),
            ("[0 1 0 0] FFT 2 GET", "(0,-1)"),
            ("[1 2 3 4] FFT IFFT RE 9 RND", "[ 1 2 3 4 ]"),
            ("[[1 2][3 4]] 1 ROW-", "[ 1 2 ]"),
            ("[[1 2][3 4]] →DIAG", "[ 1 4 ]"),
            ("[[1 2][3 4]] {2 1} GET", "3"),
            ("[[2 0][0 2]] COND", "1"),
            ("[3 4] CYLIN", "[ 5 ∡53.1301023542 ]"),
            ("[3 4] V→", "4"),
            ("3 4 →V2", "[ 3 4 ]"),
        ])
    }

    func testPrograms() throws {
        try check([
            ("0 1 10 FOR I I + NEXT", "55"),
            ("0 1 10 FOR I I + 2 STEP", "25"),
            ("1 1 8 START 2 * NEXT", "256"),
            ("1 WHILE DUP 100 < REPEAT 2 * END", "128"),
            ("1 DO 3 * UNTIL DUP 50 > END", "81"),
            (#"5 IF 3 > THEN "Y" ELSE "N" END"#, #""Y""#),
            (#"3 → X « CASE X 1 == THEN "A" END X 3 == THEN "C" END "D" END »"#, #""C""#),
            ("3 4 → A B « A SQ B SQ + √ »", "5"),
            ("5 → N 'N^2+1'", "26"),
            ("« → N « IF N 1 ≤ THEN 1 ELSE N N 1 - F * END » » 'F' STO 6 F", "720"),
            ("'F(X)=X^2+3' DEFINE 5 F", "28"),
            ("IFERR 1 0 / THEN ERRM END", #""Infinite Result""#),
            ("IFERR DROP THEN ERRN END", "# 513d"),
            (#"IFERR "A" SIN THEN ERRM END"#, #""Bad Argument Type""#),
            ("IFERR [1 2] [1 2 3] + THEN ERRM END", #""Invalid Dimension""#),
            ("5 SF 5 FS? 5 FS?C 5 FS? 3 →LIST", "{ 1 1 0 }"),
            ("3 4 > NOT", "1"),
            ("1 0 XOR", "1"),
            ("1 2 3 ROT", "1"),
            ("1 2 3 OVER", "2"),
            ("5 6 7 8 3 PICK", "6"),
            ("5 6 7 8 3 ROLL", "6"),
            ("5 6 7 DEPTH", "3"),
            ("1 2 DUP2 + + +", "6"),
            ("{1 2} TYPE", "5"),
            ("'A+B' TYPE", "9"),
            ("1 5 6 IFTE", "5"),
            ("0 5 6 IFTE", "6"),
            ("5 5 SAME", "1"),
            ("7 'A' STO 3 'A' STO+ A", "10"),
            ("7 'A' STO 'A' INCR", "8"),
        ])
    }

    func testAlgebraAndCalculus() throws {
        try check([
            ("'(X+1)^2' EXPAN EXPAN COLCT", "'1+X^2+2*X'"),
            ("'X+X' COLCT", "'2*X'"),
            ("'2*X+6=0' 'X' ISOL", "'X=-3'"),
            ("'X^2-5*X+6=0' 'X' QUAD", "'X=(5+s1)/2'"),
            ("-1 SF 'X^2-5*X+6=0' 'X' QUAD EVAL", "'X=3'"),
            ("'X^3' 'X' ∂", "'3*X^2'"),
            ("RAD 'SIN(X)' 'X' ∂", "'COS(X)'"),
            ("RAD 'X*EXP(X)' 'X' ∂", "'EXP(X)+X*EXP(X)'"),
            ("'∫(0,2,X^2,X)' →NUM 9 RND", "2.666666667"),
            ("RAD '∫(0,1,SIN(X),X)' →NUM 9 RND", ".459697694"),
            ("'Σ(K=1,100,K)' EVAL", "5050"),
            ("3 'X' STO 'X^2+1' EVAL", "10"),
            ("'X^2+Y' {X 3} | COLCT", "'9+Y'"),
            ("RAD 'EXP(X)' 'X' 2 TAYLR COLCT", "'1+.5*X^2+X'"),
            ("'A*X=B' 'X' ISOL", "'X=B/A'"),
            ("'X+1' 'X^2' *", "'(X+1)*X^2'"),
        ])
    }

    func testSolving() throws {
        try check([
            ("RAD 'COS(X)-X' 'X' 1 ROOT 10 RND", ".7390851332"),
            ("'X^2=2' 'X' 1 ROOT", "1.41421356237"),
            ("[1 -6 11 -6] PROOT 9 RND", "[ 1 2 3 ]"),
            ("[1 2 3] PCOEF", "[ 1 -6 11 -6 ]"),
            ("[1 -6 11 -6] 4 PEVAL", "6"),
            ("360 'N' STO 8 'I%YR' STO 12 'PYR' STO 100000 'PV' STO 0 'FV' STO 'PMT' TVMROOT 2 RND", "-733.76"),
        ])
    }

    func testStatistics() throws {
        try check([
            ("[[2][4][4][4][5][5][7][9]] STOΣ MEAN", "5"),
            ("[[2][4][4][4][5][5][7][9]] STOΣ SDEV", "2.1380899353"),
            ("[[2][4][4][4][5][5][7][9]] STOΣ PSDEV", "2"),
            ("[[2][4][4][4][5][5][7][9]] STOΣ VAR", "4.57142857143"),
            ("[[2][4][4][4][5][5][7][9]] STOΣ TOT", "40"),
            ("[[2][4][4][4][5][5][7][9]] STOΣ NΣ", "8"),
            ("[[2][4][4][4][5][5][7][9]] STOΣ MAXΣ", "9"),
            ("[[1 2.1][2 3.9][3 6.2][4 7.8]] STOΣ CORR 10 RND", ".9978283298"),
            ("[[1 2.1][2 3.9][3 6.2][4 7.8]] STOΣ LR 5 PREDY 9 RND", "9.85"),
            ("[[1 2.1][2 3.9][3 6.2][4 7.8]] STOΣ COV 9 RND", "3.233333333"),
            ("0 1 1.96 UTPN 9 RND", ".024997895"),
            ("2 5.991464547 UTPC 9 RND", ".05"),
            ("10 0 UTPT", ".5"),
            ("0 1 0 NDIST", ".398942280401"),
        ])
    }

    func testDatesAndTimes() throws {
        try check([
            ("1.011990 12.162026 DDAYS", "13498"),
            ("1.011990 10000 DATE+", "5.192017"),
            ("12.162026 14.3 TSTR 5 12 SUB", #""12/16/26""#),
            ("12.162026 14.3 TSTR 14 22 SUB", #""02:30:00P""#),
            ("12.162026 →DATE DATE", "12.162026"),
            ("14.3 →TIME TIME 2 TRNC", "14.3"),
            ("{12.252030 9} STOALARM", "1"),
            (#"{12.252030 9 "XMAS"} STOALARM RCLALARM 3 GET"#, #""XMAS""#),
            ("-42 SF 16.122026 1 DATE+", "17.122026"),
        ])
    }

    func testDirectories() throws {
        try check([
            ("1 'A' STO 2 'B' STO VARS", "{ B A }"),
            ("1 'A' STO 2 'B' STO 'A' PURGE VARS", "{ B }"),
            ("'D' CRDIR D PATH", "{ HOME D }"),
            ("'D' CRDIR D 5 'Q' STO UPDIR D Q", "5"),
            ("'D' CRDIR D UPDIR PATH", "{ HOME }"),
            ("1 'A' STO 2 'B' STO {A B} ORDER VARS", "{ A B }"),
            (#"1 'A' STO "X" 'B' STO 2 TVARS"#, "{ B }"),
            ("{ 5 6 } 'L' STO 'L' 2 GET", "6"),
            ("MEM 100000 >", "1"),
        ])
    }

    func testGraphics() throws {
        try check([
            ("#10d #20d BLANK SIZE", "# 20d"),
            ("#8d #1d BLANK →STR", #""GROB 8 1 00""#),
            ("ERASE {#5d #7d} PIXON {#5d #7d} PIX?", "1"),
            ("ERASE {#5d #7d} PIX?", "0"),
            ("(0,0) C→PX", "{ # 65d # 32d }"),
            ("{#65d #32d} PX→C", "(0,0)"),
            ("ERASE {#0d #0d} {#130d #0d} LINE {#77d #0d} PIX?", "1"),
            ("ERASE {#1d #1d} {#9d #9d} BOX {#9d #5d} PIX?", "1"),
            ("ERASE {#65d #32d} #10d 0 360 ARC {#75d #32d} PIX?", "1"),
        ])
    }

    // MARK: - Plotting

    private static let sine = "RAD 'SIN(X)' STEQ FUNCTION ERASE DRAX DRAW PICTURE"

    /// Every column of the plot should be lit where the curve passes through it.
    func testPlotFollowsTheCurve() throws {
        let screen = try run(Self.sine).processor.hardware.screen
        for column in 0..<131 {
            let row = 32 - Int((sin(Double(column - 65) / 10) * 10).rounded())
            XCTAssertTrue((row - 1...row + 1).contains { screen[column, $0] }, "column \(column)")
        }
        for (column, row) in [(80, 40), (20, 50), (100, 10)] { XCTAssertFalse(screen[column, row]) }
    }

    /// The menu for analysing a plot leaves its answers on the stack.
    func testFindsPointsOnAPlot() throws {
        for (key, answer) in [(Key.a, "Root: 0"), (.c, "Slope: .540302305868"), (.f, "Extrm: (1.57079632679,1)")] {
            let machine = try run(Self.sine)
            steps(machine, [Key](repeating: .right, count: 10) + [.d, key, .on, .on])
            XCTAssertEqual(machine.levelOne, answer)
        }
    }

    func testEveryPlotTypeDraws() throws {
        let plots = [
            "RAD '2*COS(3*X)' STEQ POLAR ERASE DRAW PICTURE",
            "RAD '(3*COS(T),3*SIN(2*T))' STEQ PARAMETRIC {T 0 6.3} INDEP ERASE DRAW PICTURE",
            "'X^2/9+Y^2/4=1' STEQ CONIC ERASE DRAW PICTURE",
            "'Y>X' STEQ TRUTH ERASE DRAW PICTURE",
            "RAD 'T-Y' STEQ DIFFEQ {T 0 5} INDEP 'Y' DEPND 0 5 XRNG -1 4 YRNG 0 'Y' STO ERASE DRAW PICTURE",
            "'X-Y' STEQ SLOPEFIELD ERASE DRAW PICTURE",
            "'X^2-Y^2' STEQ WIREFRAME ERASE DRAW PICTURE",
            "'X^2+Y^2' STEQ PCONTOUR ERASE DRAW PICTURE",
            "'(X+(0,1)*Y)^2' STEQ GRIDMAP ERASE DRAW PICTURE",
            "RAD {'X*COS(Y)' 'X*SIN(Y)' 'X'} STEQ PARSURFACE ERASE DRAW PICTURE",
            "[[1][2][2][3][3][3][4][4][5]] STOΣ HISTOGRAM 0 6 XRNG 0 4 YRNG ERASE DRAW PICTURE",
            "[[3][1][4][1][5]] STOΣ BARPLOT PICTURE",
            "[[1 2][2 4][3 5][4 8]] STOΣ SCATRPLOT 0 5 XRNG 0 9 YRNG ERASE DRAW PICTURE",
        ]
        for plot in plots {
            let screen = try run(plot).processor.hardware.screen
            // Above the menu, and leaving out the cursor in the middle.
            let dots = (0..<55).reduce(0) { count, y in
                count + (0..<131).count { x in !(60...70 ~= x && 27...37 ~= y) && screen[x, y] }
            }
            XCTAssertGreaterThanOrEqual(dots, 4, plot)
        }
    }

    // MARK: - The rest of the keyboard

    func testSolverMenu() throws {
        let machine = try run("'Y=M*X+B' STEQ 30 MENU")
        steps(machine, [.d2, .b, .d3, .c, .d4, .d, .shiftLeft, .a])
        XCTAssertEqual(machine.levelOne, "Y: 10")
    }

    func testMatrixAndEquationWriters() throws {
        let matrix = try started()
        steps(matrix, [.shiftRight, .enter, .d1, .enter, .d2, .enter, .down, .d3, .enter, .d4, .enter, .enter])
        XCTAssertEqual(matrix.levelOne, "[[ 1 2 ] [ 3 4 ]]")

        let equation = try started()
        steps(equation, [.shiftLeft, .enter, .d1, .divide, .alpha, .reciprocal, .right, .enter])
        XCTAssertEqual(equation.levelOne, "'1/X'")
    }

    func testAlarmGoesOff() throws {
        let machine = try run("12.162026 →DATE 8.59 →TIME {12.162026 9 \"TEA\"} STOALARM")
        XCTAssertNotEqual(machine.message, "TEA")
        machine.wait(62)
        XCTAssertEqual(machine.message, "TEA")
    }

    func testTurnsOffAndOnAgain() throws {
        let machine = try run("42")
        steps(machine, [.shiftRight, .on])
        let off = machine.processor.hardware.screen
        XCTAssertFalse((0..<64).contains { y in (0..<131).contains { off[$0, y] } })
        steps(machine, [.on])
        XCTAssertEqual(machine.levelOne, "42")
    }

    /// Opens every menu and turns all its pages, looking for instructions that aren't known.
    func testEveryMenuOpens() throws {
        let machine = try started()
        for menu in 1...117 {
            machine.press(Machine.keys(for: "\(menu)"))
            steps(machine, [.enter])
            machine.press(Machine.keys(for: "«MENU"))
            steps(machine, [.enter, .eval, .nxt, .nxt])
            XCTAssertNil(machine.processor.unknownInstruction, "menu \(menu)")
        }
        steps(machine, [.on, .shiftLeft, .del, .d6, .enter, .d7, .multiply])
        XCTAssertEqual(machine.levelOne, "42")
    }
}
