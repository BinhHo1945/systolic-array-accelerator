#!/usr/bin/env python3
"""Interactive buffered systolic-array matrix-multiply visualizer."""

from __future__ import annotations

import json
import math
import random
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

from PySide6.QtCore import Qt, QSize, QTimer
from PySide6.QtGui import QColor, QFont, QPainter, QPen
from PySide6.QtWidgets import (
    QApplication, QAbstractItemView, QFileDialog, QFormLayout, QGridLayout,
    QGroupBox, QHBoxLayout, QHeaderView, QLabel, QMainWindow, QMessageBox,
    QPushButton, QScrollArea, QSizePolicy, QSpinBox, QSplitter,
    QTableWidget, QTableWidgetItem, QVBoxLayout, QWidget,
)


@dataclass(frozen=True)
class ArrayConfig:
    a_rows: int
    inner: int
    b_cols: int
    a_width: int
    b_width: int
    output_width: int

    @property
    def product_width(self) -> int:
        return self.a_width + self.b_width

    @property
    def accumulator_width(self) -> int:
        return self.product_width + math.ceil(math.log2(self.inner)) if self.inner > 1 else self.product_width

    @property
    def input_load_cycles(self) -> int:
        return max(self.a_rows, self.b_cols)

    @property
    def pe_cycles(self) -> int:
        """Clock count needed for the skewed wavefront to clear the PE grid."""
        return self.a_rows + self.inner + self.b_cols - 2

    @property
    def total_cycles(self) -> int:
        # First vector needs a complete serial fill.  Every later PE cycle
        # overlaps its compute with the first serial word of the next vector.
        input_and_compute = self.pe_cycles * self.input_load_cycles + 1
        return input_and_compute + self.a_rows * (1 + self.b_cols)


@dataclass
class TimelineState:
    phase: str
    description: str
    left_buffer: list[Optional[int]]
    top_buffer: list[Optional[int]]
    a_registers: list[list[Optional[int]]]
    b_registers: list[list[Optional[int]]]
    accumulators: list[list[Optional[int]]]
    products: list[list[Optional[int]]]
    output_shift_register: list[Optional[int]]
    output_matrix: list[list[Optional[int]]]
    a_source: Optional[tuple[int, int]] = None
    b_source: Optional[tuple[int, int]] = None
    o_destination: Optional[tuple[int, int]] = None


def matrix_copy(matrix: list[list[Optional[int]]]) -> list[list[Optional[int]]]:
    return [list(row) for row in matrix]


class SystolicArrayCanvas(QWidget):
    """Draws the serial buffers, processing-element array, and output register."""

    def __init__(self, parent: Optional[QWidget] = None) -> None:
        super().__init__(parent)
        self.setMinimumSize(760, 650)
        self.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Expanding)
        self.config = ArrayConfig(3, 3, 3, 4, 4, 4)
        self.state = TimelineState(
            "ready", "Ready", [None] * 3, [None] * 3,
            [[None] * 3 for _ in range(3)], [[None] * 3 for _ in range(3)],
            [[0] * 3 for _ in range(3)], [[None] * 3 for _ in range(3)],
            [None] * 3, [[None] * 3 for _ in range(3)],
        )
        self.cycle_index = self.total_cycles = 0
        self.matrix_a: list[list[int]] = [[0] * 3 for _ in range(3)]
        self.matrix_b: list[list[int]] = [[0] * 3 for _ in range(3)]

    def set_state(
        self,
        config: ArrayConfig,
        state: TimelineState,
        index: int,
        total: int,
        matrix_a: list[list[int]],
        matrix_b: list[list[int]],
    ) -> None:
        self.config, self.state = config, state
        self.cycle_index, self.total_cycles = index, total
        self.matrix_a, self.matrix_b = matrix_a, matrix_b
        self.update()

    @staticmethod
    def _bits(value: Optional[int], width: int) -> str:
        return "—" if value is None else f"{value} · {value:0{width}b}"

    @staticmethod
    def _arrow(painter: QPainter, x1: int, y1: int, x2: int, y2: int, color: QColor) -> None:
        painter.setPen(QPen(color, 1.6))
        painter.drawLine(x1, y1, x2, y2)
        if abs(x2 - x1) >= abs(y2 - y1):
            direction = 1 if x2 >= x1 else -1
            painter.drawLine(x2 - 6 * direction, y2 - 4, x2, y2)
            painter.drawLine(x2 - 6 * direction, y2 + 4, x2, y2)
        else:
            direction = 1 if y2 >= y1 else -1
            painter.drawLine(x2 - 4, y2 - 6 * direction, x2, y2)
            painter.drawLine(x2 + 4, y2 - 6 * direction, x2, y2)

    def _buffer_cell(self, painter: QPainter, x: int, y: int, w: int, h: int, value: Optional[int], label: str, bits: int, color: QColor) -> None:
        painter.setPen(QPen(QColor("#4a6c91"), 1.1))
        painter.setBrush(QColor("#17314d") if value is not None else QColor("#102033"))
        painter.drawRoundedRect(x, y, w, h, 6, 6)
        painter.setFont(QFont("Sans Serif", 7, QFont.Weight.DemiBold))
        painter.setPen(QColor("#b8cae1"))
        painter.drawText(x + 5, y + 13, label)
        painter.setFont(QFont("Monospace", 8))
        painter.setPen(color if value is not None else QColor("#71829a"))
        painter.drawText(x + 5, y + h - 9, self._bits(value, bits)[:17])

    def _matrix_block(
        self,
        painter: QPainter,
        x: int,
        y: int,
        title: str,
        values: list[list[Optional[int]]],
        color: QColor,
        highlight: Optional[tuple[int, int]],
        cell: int,
    ) -> None:
        """Draw a compact source/destination matrix outside the hardware core."""
        painter.setFont(QFont("Sans Serif", 8, QFont.Weight.DemiBold))
        painter.setPen(color)
        painter.drawText(x, y - 8, title)
        for row, row_values in enumerate(values):
            for col, value in enumerate(row_values):
                cell_x, cell_y = x + col * cell, y + row * cell
                selected = highlight == (row, col)
                painter.setPen(QPen(color if selected else QColor("#3e5570"), 2.5 if selected else 1.0))
                painter.setBrush(QColor("#1d3c50") if selected else QColor("#102033"))
                painter.drawRect(cell_x, cell_y, cell - 2, cell - 2)
                painter.setFont(QFont("Monospace", 8 if cell >= 24 else 7))
                painter.setPen(color if selected else QColor("#c0cfdf"))
                text = "—" if value is None else str(value)
                painter.drawText(cell_x, cell_y, cell - 2, cell - 2, Qt.AlignmentFlag.AlignCenter, text)

    def paintEvent(self, event) -> None:  # type: ignore[override]
        del event
        painter = QPainter(self)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        painter.fillRect(self.rect(), QColor("#08111f"))
        cfg, state = self.config, self.state
        m, n = cfg.a_rows, cfg.b_cols
        width, height = self.width(), self.height()

        painter.setFont(QFont("Sans Serif", 11, QFont.Weight.DemiBold))
        painter.setPen(QColor("#e4efff"))
        painter.drawText(16, 26, f"Buffered systolic array  ·  cycle {self.cycle_index} / {self.total_cycles}")
        painter.setFont(QFont("Sans Serif", 9))
        painter.setPen(QColor("#9ab0ca"))
        painter.drawText(16, 47, "Serial-load a skewed A/B wave → advance one PE cycle → serial-drain output rows")

        # The full A/B/O matrices sit outside a clearly separated hardware core.
        matrix_cell = 26
        a_width = cfg.inner * matrix_cell
        left_base = 14 + a_width + 30 + 78 + 20
        usable_w = max(210, width - left_base - 30)
        cell_w = min(150, max(72, usable_w // n))
        grid_w = cell_w * n
        x0 = left_base + max(0, (usable_w - grid_w) // 2)
        left_x = x0 - 91
        b_height = cfg.inner * matrix_cell
        b_x, b_y = x0 + max(0, (grid_w - n * matrix_cell) // 2), 70
        top_y = b_y + b_height + 34
        o_height = m * matrix_cell
        usable_h = max(160, height - (top_y + 62) - 31 - 48 - 76 - o_height - 22)
        cell_h = min(112, max(70, usable_h // m))
        grid_h = cell_h * m
        y0 = top_y + 62
        output_y = y0 + grid_h + 31
        a_x, a_y = 14, y0 + max(0, (grid_h - m * matrix_cell) // 2)
        o_x, o_y = x0 + max(0, (grid_w - n * matrix_cell) // 2), output_y + 76

        # External source/destination matrices.
        self._matrix_block(painter, a_x, a_y, "Matrix A", self.matrix_a, QColor("#71dec8"), state.a_source, matrix_cell)
        self._matrix_block(painter, b_x, b_y, "Matrix B", self.matrix_b, QColor("#ffd27c"), state.b_source, matrix_cell)
        self._matrix_block(painter, o_x, o_y, "Matrix O", state.output_matrix, QColor("#e5aaff"), state.o_destination, matrix_cell)

        # A bordered, labelled core makes its buffers visibly distinct from A/B/O.
        core_x, core_y = left_x - 12, top_y - 24
        core_right, core_bottom = x0 + grid_w + 12, output_y + 60
        painter.setPen(QPen(QColor("#55789f"), 1.6, Qt.PenStyle.DashLine))
        painter.setBrush(Qt.BrushStyle.NoBrush)
        painter.drawRoundedRect(core_x, core_y, core_right - core_x, core_bottom - core_y, 12, 12)
        painter.setFont(QFont("Sans Serif", 8, QFont.Weight.DemiBold))
        painter.setPen(QColor("#93b6dc"))
        painter.drawText(core_x + 12, core_y + 16, "SYSTOLIC ARRAY CORE")

        # Top B buffer: B[k,0], B[k,1], ... enters on the right and shifts left.
        painter.setFont(QFont("Sans Serif", 8, QFont.Weight.DemiBold))
        painter.setPen(QColor("#ffd27c"))
        painter.drawText(x0, top_y - 8, "Top input shift buffer  ·  skewed B wave")
        for col in range(n):
            x = x0 + col * cell_w + 3
            self._buffer_cell(painter, x, top_y, cell_w - 6, 48, state.top_buffer[col], f"B column {col}", cfg.b_width, QColor("#ffd27c"))
            center_x = x0 + col * cell_w + cell_w // 2
            self._arrow(painter, center_x, top_y + 49, center_x, y0 - 3, QColor("#80683d"))
        self._arrow(painter, x0 + grid_w + 24, top_y + 24, x0 + grid_w - 4, top_y + 24, QColor("#ffd27c"))
        painter.setFont(QFont("Sans Serif", 7))
        painter.setPen(QColor("#ffd27c"))
        painter.drawText(x0 + grid_w + 28, top_y + 20, "serial B in")

        # Left A buffer: A[0,k], A[1,k], ... enters at the bottom and shifts up.
        painter.save()
        painter.translate(18, y0 + grid_h // 2 + 52)
        painter.rotate(-90)
        painter.setFont(QFont("Sans Serif", 8, QFont.Weight.DemiBold))
        painter.setPen(QColor("#71dec8"))
        painter.drawText(0, 0, "Left input shift buffer  ·  skewed A wave")
        painter.restore()
        for row in range(m):
            y = y0 + row * cell_h + 3
            self._buffer_cell(painter, left_x, y, 78, cell_h - 6, state.left_buffer[row], f"A row {row}", cfg.a_width, QColor("#71dec8"))
            center_y = y0 + row * cell_h + cell_h // 2
            self._arrow(painter, left_x + 79, center_y, x0 - 3, center_y, QColor("#427f75"))
        self._arrow(painter, left_x + 39, y0 + grid_h + 25, left_x + 39, y0 + grid_h - 4, QColor("#71dec8"))
        painter.setFont(QFont("Sans Serif", 7))
        painter.setPen(QColor("#71dec8"))
        painter.drawText(left_x - 12, y0 + grid_h + 39, "serial A in")

        # Highlight the current serial insertion from Matrix A/B to the buffer tails.
        if state.phase in ("load", "compute_load"):
            top_tail_x = x0 + (n - 1) * cell_w + 3
            left_tail_y = y0 + (m - 1) * cell_h + 3
            painter.setPen(QPen(QColor("#ffd27c"), 2.7))
            painter.setBrush(Qt.BrushStyle.NoBrush)
            painter.drawRoundedRect(top_tail_x, top_y, cell_w - 6, 48, 6, 6)
            painter.setPen(QPen(QColor("#71dec8"), 2.7))
            painter.drawRoundedRect(left_x, left_tail_y, 78, cell_h - 6, 6, 6)
            if state.a_source is not None:
                source_x = a_x + state.a_source[1] * matrix_cell + matrix_cell // 2
                source_y = a_y + state.a_source[0] * matrix_cell + matrix_cell // 2
                self._arrow(painter, source_x, source_y, left_x + 39, y0 + grid_h + 18, QColor("#52f0cf"))
            if state.b_source is not None:
                source_x = b_x + state.b_source[1] * matrix_cell + matrix_cell // 2
                source_y = b_y + state.b_source[0] * matrix_cell + matrix_cell // 2
                self._arrow(painter, source_x, source_y, x0 + grid_w - cell_w // 2, top_y + 23, QColor("#ffe09a"))

        # PE grid: every PE takes A from its left neighbor and B from its top neighbor.
        for row in range(m):
            for col in range(n):
                x, y = x0 + col * cell_w + 3, y0 + row * cell_h + 3
                product = state.products[row][col]
                painter.setPen(QPen(QColor("#3d668f"), 1.2))
                painter.setBrush(QColor("#1d4266") if product is not None else QColor("#12243a"))
                painter.drawRoundedRect(x, y, cell_w - 6, cell_h - 6, 8, 8)
                painter.setFont(QFont("Sans Serif", 8, QFont.Weight.DemiBold))
                painter.setPen(QColor("#e8f2ff"))
                painter.drawText(x + 8, y + 16, f"PE [{row},{col}]")
                painter.setFont(QFont("Monospace", 8))
                painter.setPen(QColor("#72e4cf"))
                painter.drawText(x + 8, y + 36, f"A {self._bits(state.a_registers[row][col], cfg.a_width)}"[:23])
                painter.setPen(QColor("#ffd27c"))
                painter.drawText(x + 8, y + 53, f"B {self._bits(state.b_registers[row][col], cfg.b_width)}"[:23])
                painter.setPen(QColor("#c7d6e9"))
                painter.drawText(x + 8, y + 71, f"× {product if product is not None else '—'}")
                painter.setPen(QColor("#e5b9ff"))
                painter.drawText(x + 8, y + min(cell_h - 9, 91), f"Σ {self._bits(state.accumulators[row][col], cfg.accumulator_width)}"[:23])

        # A complete row arrives here after a down shift, then shifts left to O serially.
        painter.setFont(QFont("Sans Serif", 8, QFont.Weight.DemiBold))
        painter.setPen(QColor("#e5aaff"))
        painter.drawText(x0, output_y - 8, f"Output shift register  ·  quantized to {cfg.output_width} bits")
        for col in range(n):
            x = x0 + col * cell_w + 3
            self._buffer_cell(painter, x, output_y, cell_w - 6, 48, state.output_shift_register[col], f"O column {col}", cfg.output_width, QColor("#e5aaff"))
            center_x = x0 + col * cell_w + cell_w // 2
            self._arrow(painter, center_x, y0 + grid_h - 2, center_x, output_y - 3, QColor("#87558f"))
        self._arrow(painter, x0 + 3, output_y + 58, x0 + grid_w - 6, output_y + 58, QColor("#e5aaff"))
        painter.setFont(QFont("Sans Serif", 7))
        painter.setPen(QColor("#e5aaff"))
        painter.drawText(x0 + grid_w + 5, output_y + 62, "serial O out →")
        if state.o_destination is not None:
            destination_x = o_x + state.o_destination[1] * matrix_cell + matrix_cell // 2
            destination_y = o_y + state.o_destination[0] * matrix_cell + matrix_cell // 2
            self._arrow(painter, x0 + cell_w // 2, output_y + 52, destination_x, destination_y, QColor("#f0b9ff"))
        painter.end()

    def sizeHint(self) -> QSize:  # type: ignore[override]
        return QSize(1050, 720)


class SystolicArrayVisualizer(QMainWindow):
    def __init__(self) -> None:
        super().__init__()
        self.setWindowTitle("Systolic Array Multiplier Visualizer")
        self.resize(1560, 990)
        self._building_matrices = False
        self.play_timer = QTimer(self)
        self.play_timer.setInterval(480)
        self.play_timer.timeout.connect(self._play_tick)
        self.a_table: Optional[QTableWidget] = None
        self.b_table: Optional[QTableWidget] = None
        self.output_table: Optional[QTableWidget] = None
        self._make_controls()
        self._make_layout()
        self._rebuild_matrix_editors()
        self._rebuild_timeline()

    # ---------- UI ----------

    def _make_controls(self) -> None:
        self.a_rows_spin = self._spin(1, 8, 3)
        self.inner_spin = self._spin(1, 8, 3)
        self.b_rows_spin = self._spin(1, 8, 3)
        self.b_rows_spin.setEnabled(False)
        self.b_rows_spin.setToolTip("Locked to Matrix A columns (K).")
        self.b_cols_spin = self._spin(1, 8, 3)
        self.a_bits_spin = self._spin(1, 16, 4)
        self.b_bits_spin = self._spin(1, 16, 4)
        self.output_bits_spin = self._spin(1, 32, 4)
        for spin in (self.a_rows_spin, self.inner_spin, self.b_cols_spin, self.a_bits_spin, self.b_bits_spin, self.output_bits_spin):
            spin.valueChanged.connect(self._rebuild_matrix_editors)
        self.random_a_button, self.random_b_button, self.easy_button = QPushButton("Randomize A"), QPushButton("Randomize B"), QPushButton("Easy numbers")
        self.random_a_button.clicked.connect(lambda: self._fill_random("A"))
        self.random_b_button.clicked.connect(lambda: self._fill_random("B"))
        self.easy_button.clicked.connect(self._fill_easy)
        self.export_button = QPushButton("Export test vector…")
        self.export_button.clicked.connect(self.export_test_vector)
        self.reset_button, self.back_button = QPushButton("↺ Reset"), QPushButton("◀ Step backward")
        self.forward_button, self.play_button = QPushButton("Step forward ▶"), QPushButton("▶ Play")
        self.reset_button.clicked.connect(self.reset_timeline)
        self.back_button.clicked.connect(self.step_backward)
        self.forward_button.clicked.connect(self.step_forward)
        self.play_button.clicked.connect(self.toggle_playback)
        self.status_label, self.timeline_label, self.width_label = QLabel(), QLabel(), QLabel()
        self.status_label.setObjectName("statusLabel")
        self.status_label.setWordWrap(True)
        self.timeline_label.setObjectName("timelineLabel")
        self.timeline_label.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.width_label.setObjectName("widthLabel")
        self.width_label.setWordWrap(True)

    def _make_layout(self) -> None:
        central = QWidget()
        layout = QVBoxLayout(central)
        layout.setContentsMargins(14, 14, 14, 14)
        layout.setSpacing(9)
        title = QLabel("Buffered Systolic Array Matrix Multiplier")
        title.setObjectName("heading")
        subtitle = QLabel("Triangularly skewed A and B values serially load input buffers before each PE cycle; output rows then shift and drain into O.")
        subtitle.setObjectName("subheading")
        layout.addWidget(title)
        layout.addWidget(subtitle)
        splitter = QSplitter(Qt.Orientation.Horizontal)
        splitter.addWidget(self._configuration_panel())
        splitter.addWidget(self._visualization_panel())
        splitter.setSizes([410, 1110])
        layout.addWidget(splitter, 1)
        self.setCentralWidget(central)
        self.setStyleSheet("""
            QMainWindow, QWidget { background: #0b1422; color: #dce9fb; }
            #heading { color: #f1f7ff; font-size: 23px; font-weight: 700; }
            #subheading { color: #98acc5; font-size: 12px; padding-bottom: 4px; }
            QGroupBox { border: 1px solid #29425f; border-radius: 8px; margin-top: 12px; padding: 12px 9px 9px; font-weight: 600; color: #c6dbf6; }
            QGroupBox::title { subcontrol-origin: margin; left: 10px; padding: 0 4px; }
            QLabel { color: #dce9fb; }
            #statusLabel { background: #12243a; border-left: 3px solid #67d8c2; border-radius: 4px; padding: 9px; color: #deefff; }
            #timelineLabel { color: #c4d8f2; font-size: 14px; font-weight: 700; padding: 3px; }
            #widthLabel { color: #acbed5; padding: 4px 2px; }
            QSpinBox { background: #142740; border: 1px solid #3a5b7f; border-radius: 4px; padding: 4px; min-width: 75px; }
            QSpinBox:disabled { color: #8999ad; background: #101a28; }
            QPushButton { background: #1b3f68; border: 1px solid #3d6e9e; border-radius: 5px; padding: 7px 9px; color: #e7f1ff; }
            QPushButton:hover { background: #265586; }
            QPushButton:disabled { background: #152332; color: #70829a; border-color: #25394e; }
            QTableWidget { background: #0f1d2e; border: 1px solid #2d4a68; gridline-color: #28435f; }
            QHeaderView::section { background: #1b3654; color: #cfe4ff; border: 0; padding: 4px; }
            QScrollArea { border: 0; } QSplitter::handle { background: #26415e; width: 2px; }
        """)

    def _configuration_panel(self) -> QWidget:
        content, layout = QWidget(), QVBoxLayout()
        content.setLayout(layout)
        layout.setContentsMargins(0, 0, 7, 0)
        dims = QGroupBox("Matrix dimensions and widths")
        form = QFormLayout(dims)
        form.setLabelAlignment(Qt.AlignmentFlag.AlignRight)
        for label, widget in (("A rows (M)", self.a_rows_spin), ("A columns (K)", self.inner_spin), ("B rows", self.b_rows_spin), ("B columns (N)", self.b_cols_spin), ("A input width", self.a_bits_spin), ("B input width", self.b_bits_spin), ("O output width", self.output_bits_spin)):
            form.addRow(label, widget)
        note = QLabel("B rows are locked to K. All values are unsigned; A, B, and O widths are independent.")
        note.setWordWrap(True); note.setStyleSheet("color: #94aac5; font-weight: normal;")
        form.addRow(note)
        layout.addWidget(dims)
        data_group = QGroupBox("Input matrices")
        data_layout = QVBoxLayout(data_group)
        self.matrix_editor_layout = QVBoxLayout()
        data_layout.addLayout(self.matrix_editor_layout)
        buttons = QGridLayout()
        buttons.addWidget(self.random_a_button, 0, 0); buttons.addWidget(self.random_b_button, 0, 1); buttons.addWidget(self.easy_button, 1, 0, 1, 2)
        data_layout.addLayout(buttons)
        layout.addWidget(data_group)
        sizing = QGroupBox("Fixed-point sizing and schedule")
        sizing_layout = QVBoxLayout(sizing); sizing_layout.addWidget(self.width_label)
        layout.addWidget(sizing); layout.addWidget(self.export_button); layout.addStretch(1)
        scroll = QScrollArea(); scroll.setWidgetResizable(True); scroll.setWidget(content)
        return scroll

    def _visualization_panel(self) -> QWidget:
        panel, layout = QWidget(), QVBoxLayout()
        panel.setLayout(layout)
        layout.setContentsMargins(7, 0, 0, 0); layout.setSpacing(8)
        layout.addWidget(self.status_label)
        self.canvas = SystolicArrayCanvas(); layout.addWidget(self.canvas, 1)
        # Matrix O is drawn directly beneath the output shift register in the canvas.
        # Keep this detached layout as the model-backed table used by the export/UI state.
        self.output_holder = QVBoxLayout()
        controls = QGroupBox("Playback controls")
        row = QHBoxLayout(controls)
        row.addWidget(self.reset_button); row.addWidget(self.back_button); row.addWidget(self.timeline_label, 1); row.addWidget(self.forward_button); row.addWidget(self.play_button)
        layout.addWidget(controls)
        return panel

    @staticmethod
    def _spin(minimum: int, maximum: int, value: int) -> QSpinBox:
        spin = QSpinBox(); spin.setRange(minimum, maximum); spin.setValue(value)
        return spin

    # ---------- Matrix editors ----------

    def config(self) -> ArrayConfig:
        return ArrayConfig(self.a_rows_spin.value(), self.inner_spin.value(), self.b_cols_spin.value(), self.a_bits_spin.value(), self.b_bits_spin.value(), self.output_bits_spin.value())

    @staticmethod
    def _clear_layout(layout: QVBoxLayout) -> None:
        while layout.count():
            item = layout.takeAt(0)
            if item.widget() is not None:
                item.widget().deleteLater()
            elif item.layout() is not None:
                SystolicArrayVisualizer._clear_layout(item.layout())

    @staticmethod
    def _matrix_values(table: Optional[QTableWidget]) -> list[list[int]]:
        if table is None:
            return []
        return [[table.cellWidget(row, col).value() if isinstance(table.cellWidget(row, col), QSpinBox) else 0 for col in range(table.columnCount())] for row in range(table.rowCount())]

    def _rebuild_matrix_editors(self) -> None:
        if self._building_matrices:
            return
        self._stop_playback(); self._building_matrices = True
        old_a, old_b = self._matrix_values(self.a_table), self._matrix_values(self.b_table)
        self.b_rows_spin.setValue(self.inner_spin.value())
        cfg = self.config(); self._clear_layout(self.matrix_editor_layout)
        self.a_table = self._make_matrix_table(cfg.a_rows, cfg.inner, cfg.a_width, old_a)
        self.b_table = self._make_matrix_table(cfg.inner, cfg.b_cols, cfg.b_width, old_b)
        self.matrix_editor_layout.addWidget(self._table_group("Matrix A", self.a_table))
        self.matrix_editor_layout.addWidget(self._table_group("Matrix B", self.b_table))
        self._building_matrices = False; self._update_width_label()
        if hasattr(self, "canvas"):
            self._rebuild_timeline()

    def _make_matrix_table(self, rows: int, cols: int, bits: int, previous: list[list[int]]) -> QTableWidget:
        table = QTableWidget(rows, cols)
        table.setHorizontalHeaderLabels([f"c{col}" for col in range(cols)]); table.setVerticalHeaderLabels([f"r{row}" for row in range(rows)])
        table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        table.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.Stretch); table.verticalHeader().setSectionResizeMode(QHeaderView.ResizeMode.ResizeToContents)
        table.setFixedHeight(min(255, 45 + rows * 40)); maximum = (1 << bits) - 1
        for row in range(rows):
            for col in range(cols):
                editor = QSpinBox(); editor.setRange(0, maximum)
                editor.setValue(min(previous[row][col] if row < len(previous) and col < len(previous[row]) else 0, maximum))
                editor.valueChanged.connect(self._matrix_value_changed); table.setCellWidget(row, col, editor)
        return table

    @staticmethod
    def _table_group(title: str, table: QTableWidget) -> QGroupBox:
        group = QGroupBox(title); layout = QVBoxLayout(group); layout.setContentsMargins(7, 10, 7, 7); layout.addWidget(table)
        return group

    def _matrix_value_changed(self, value: int) -> None:
        del value
        if not self._building_matrices and hasattr(self, "canvas"):
            self._rebuild_timeline()

    def _write_values(self, table: QTableWidget, values: list[list[int]]) -> None:
        self._building_matrices = True
        for row, row_values in enumerate(values):
            for col, value in enumerate(row_values):
                editor = table.cellWidget(row, col)
                if isinstance(editor, QSpinBox): editor.setValue(value)
        self._building_matrices = False; self._rebuild_timeline()

    def _fill_random(self, name: str) -> None:
        table = self.a_table if name == "A" else self.b_table
        bits = self.a_bits_spin.value() if name == "A" else self.b_bits_spin.value()
        if table is not None:
            maximum = (1 << bits) - 1
            self._write_values(table, [[random.randint(0, maximum) for _ in range(table.columnCount())] for _ in range(table.rowCount())])

    def _fill_easy(self) -> None:
        if self.a_table is None or self.b_table is None: return
        a_span, b_span = max(1, min(9, (1 << self.a_bits_spin.value()) - 1)), max(1, min(9, (1 << self.b_bits_spin.value()) - 1))
        self._building_matrices = True
        for table, values in ((self.a_table, [[1 + ((r + c) % a_span) for c in range(self.a_table.columnCount())] for r in range(self.a_table.rowCount())]), (self.b_table, [[1 + ((2 * r + c) % b_span) for c in range(self.b_table.columnCount())] for r in range(self.b_table.rowCount())])):
            for row, row_values in enumerate(values):
                for col, value in enumerate(row_values):
                    editor = table.cellWidget(row, col)
                    if isinstance(editor, QSpinBox): editor.setValue(value)
        self._building_matrices = False; self._rebuild_timeline()

    # ---------- Reversible cycle timeline ----------

    def _rebuild_timeline(self) -> None:
        if self._building_matrices or self.a_table is None or self.b_table is None: return
        self._stop_playback()
        cfg, a, b = self.config(), self._matrix_values(self.a_table), self._matrix_values(self.b_table)
        m, n = cfg.a_rows, cfg.b_cols
        left, top = [None] * m, [None] * n
        # Hardware registers power up cleared.  Zero is a real value, not an absent token.
        a_regs, b_regs = [[0] * n for _ in range(m)], [[0] * n for _ in range(m)]
        sums, products = [[0] * n for _ in range(m)], [[None] * n for _ in range(m)]
        out_reg, output = [None] * n, [[None] * n for _ in range(m)]
        states: list[TimelineState] = []

        def snapshot(
            phase: str,
            text: str,
            a_source: Optional[tuple[int, int]] = None,
            b_source: Optional[tuple[int, int]] = None,
            o_destination: Optional[tuple[int, int]] = None,
        ) -> None:
            states.append(TimelineState(
                phase, text, list(left), list(top), matrix_copy(a_regs), matrix_copy(b_regs),
                matrix_copy(sums), matrix_copy(products), list(out_reg), matrix_copy(output),
                a_source, b_source, o_destination,
            ))

        def skew_vectors(pe_cycle: int) -> tuple[list[int], list[int]]:
            """Return the zero-filled inputs needed for one future PE cycle."""
            return (
                [a[row][pe_cycle - row] if 0 <= pe_cycle - row < cfg.inner else 0 for row in range(m)],
                [b[pe_cycle - col][col] if 0 <= pe_cycle - col < cfg.inner else 0 for col in range(n)],
            )

        def sources_for(pe_cycle: int, serial_slot: int) -> tuple[Optional[tuple[int, int]], Optional[tuple[int, int]]]:
            a_k, b_k = pe_cycle - serial_slot, pe_cycle - serial_slot
            a_source = (serial_slot, a_k) if serial_slot < m and 0 <= a_k < cfg.inner else None
            b_source = (b_k, serial_slot) if serial_slot < n and 0 <= b_k < cfg.inner else None
            return a_source, b_source

        def append_serial_load(pe_cycle: int, serial_slot: int, phase: str = "load", keep_products: bool = False) -> None:
            nonlocal left, top, products
            left_vector, top_vector = skew_vectors(pe_cycle)
            if serial_slot < m:
                left = left[1:] + [left_vector[serial_slot]]
            if serial_slot < n:
                top = top[1:] + [top_vector[serial_slot]]
            if not keep_products:
                products = [[None] * n for _ in range(m)]
            a_source, b_source = sources_for(pe_cycle, serial_slot)
            a_text = f"A[{a_source[0]},{a_source[1]}]={left_vector[serial_slot]}" if a_source else f"A row {serial_slot} zero-fill"
            b_text = f"B[{b_source[0]},{b_source[1]}]={top_vector[serial_slot]}" if b_source else f"B column {serial_slot} zero-fill"
            snapshot(phase, f"PE cycle {pe_cycle}, input shift {serial_slot + 1}/{cfg.input_load_cycles}: {a_text}; {b_text}.", a_source, b_source)

        def append_pe_cycle(pe_cycle: int) -> None:
            nonlocal a_regs, b_regs, products, sums
            products = [[None] * n for _ in range(m)]
            next_a, next_b = [[0] * n for _ in range(m)], [[0] * n for _ in range(m)]
            for row in range(m):
                for col in range(n):
                    a_value = left[row] if col == 0 else a_regs[row][col - 1]
                    b_value = top[col] if row == 0 else b_regs[row - 1][col]
                    next_a[row][col], next_b[row][col] = a_value or 0, b_value or 0
                    products[row][col] = (a_value or 0) * (b_value or 0)
                    sums[row][col] = (sums[row][col] or 0) + products[row][col]
            a_regs, b_regs = next_a, next_b

        snapshot("ready", "Ready. Step forward to serially fill the first triangularly skewed A and B input buffers.")
        # The first PE cycle needs a complete vector before anything can advance.
        for serial_slot in range(cfg.input_load_cycles):
            append_serial_load(0, serial_slot)
        for pe_cycle in range(cfg.pe_cycles):
            append_pe_cycle(pe_cycle)
            if pe_cycle + 1 < cfg.pe_cycles:
                # The PE edge samples the old, complete buffers, then shifts in the
                # first A/B word for the following cycle at that same edge.
                append_serial_load(pe_cycle + 1, 0, "compute_load", keep_products=True)
                states[-1].description = (
                    f"PE cycle {pe_cycle}: A advanced right and B advanced down while "
                    f"input shift 1/{cfg.input_load_cycles} for PE cycle {pe_cycle + 1} entered the buffers."
                )
                for serial_slot in range(1, cfg.input_load_cycles):
                    append_serial_load(pe_cycle + 1, serial_slot)
            else:
                snapshot("compute", f"Final PE cycle {pe_cycle}: A advanced right and B advanced down; the wavefront has cleared the array.")
        mask = (1 << cfg.output_width) - 1
        for result_row in range(m - 1, -1, -1):
            products = [[None] * n for _ in range(m)]
            out_reg = [value & mask if value is not None else None for value in sums[m - 1]]
            sums = [[None] * n] + [list(sums[row]) for row in range(m - 1)]
            snapshot("down_shift", f"Shift accumulators down: C[{result_row},:] loaded into the output register and quantized to {cfg.output_width} bits.")
            for col in range(n):
                emitted = out_reg[0]; output[result_row][col] = emitted; out_reg = out_reg[1:] + [None]
                snapshot("output_serial", f"Serial output {col + 1}/{n}: placed O[{result_row},{col}] = {emitted if emitted is not None else '—'}.", o_destination=(result_row, col))
        self.timeline, self.timeline_index, self.timeline_total, self.sim_config = states, 0, len(states) - 1, cfg
        self.sim_a, self.sim_b = a, b
        self._rebuild_output_table(); self._show_timeline_state(0)

    def _show_timeline_state(self, index: int) -> None:
        if not hasattr(self, "timeline"): return
        self.timeline_index = max(0, min(index, self.timeline_total)); state = self.timeline[self.timeline_index]
        self.canvas.set_state(self.sim_config, state, self.timeline_index, self.timeline_total, self.sim_a, self.sim_b)
        self.status_label.setText(state.description); self.timeline_label.setText(f"Cycle {self.timeline_index} of {self.timeline_total} total")
        self.back_button.setEnabled(self.timeline_index > 0); self.forward_button.setEnabled(self.timeline_index < self.timeline_total); self.reset_button.setEnabled(self.timeline_index > 0)
        self._refresh_output_table(state.output_matrix)
        if self.timeline_index >= self.timeline_total: self._stop_playback()

    def reset_timeline(self) -> None:
        self._stop_playback(); self._show_timeline_state(0)

    def step_backward(self) -> None:
        self._stop_playback(); self._show_timeline_state(self.timeline_index - 1)

    def step_forward(self) -> None:
        self._stop_playback(); self._show_timeline_state(self.timeline_index + 1)

    def toggle_playback(self) -> None:
        if self.play_timer.isActive(): self._stop_playback(); return
        if self.timeline_index >= self.timeline_total: self._show_timeline_state(0)
        self.play_timer.start(); self.play_button.setText("❚❚ Pause")

    def _play_tick(self) -> None:
        if self.timeline_index >= self.timeline_total: self._stop_playback()
        else: self._show_timeline_state(self.timeline_index + 1)

    def _stop_playback(self) -> None:
        if self.play_timer.isActive(): self.play_timer.stop()
        if hasattr(self, "play_button"): self.play_button.setText("▶ Play")

    # ---------- Output and export ----------

    def _rebuild_output_table(self) -> None:
        self._clear_layout(self.output_holder); cfg = self.sim_config
        table = QTableWidget(cfg.a_rows, cfg.b_cols)
        table.setHorizontalHeaderLabels([f"O[*,{col}]" for col in range(cfg.b_cols)]); table.setVerticalHeaderLabels([f"O[{row},*]" for row in range(cfg.a_rows)])
        table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers); table.setSelectionMode(QAbstractItemView.SelectionMode.NoSelection)
        table.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.Stretch); table.verticalHeader().setSectionResizeMode(QHeaderView.ResizeMode.ResizeToContents)
        table.setFixedHeight(min(230, 42 + cfg.a_rows * 43)); self.output_table = table; self.output_holder.addWidget(table)

    def _refresh_output_table(self, output: list[list[Optional[int]]]) -> None:
        if self.output_table is None: return
        for row, values in enumerate(output):
            for col, value in enumerate(values):
                item = QTableWidgetItem("waiting" if value is None else f"{value}\n{value:0{self.sim_config.output_width}b}")
                item.setForeground(QColor("#7f91a8") if value is None else QColor("#e4bcff")); item.setTextAlignment(Qt.AlignmentFlag.AlignCenter)
                self.output_table.setItem(row, col, item)

    @staticmethod
    def _full_result(cfg: ArrayConfig, a: list[list[int]], b: list[list[int]]) -> list[list[int]]:
        return [[sum(a[row][k] * b[k][col] for k in range(cfg.inner)) for col in range(cfg.b_cols)] for row in range(cfg.a_rows)]

    def export_test_vector(self) -> None:
        cfg, a, b = self.config(), self._matrix_values(self.a_table), self._matrix_values(self.b_table)
        full = self._full_result(cfg, a, b); mask = (1 << cfg.output_width) - 1; quantized = [[value & mask for value in row] for row in full]
        def serial_word(pe_cycle: int, step: int, overlap: Optional[int] = None) -> dict[str, Optional[int]]:
            return {
                "pe_cycle_being_prepared": pe_cycle,
                "serial_step": step,
                "overlapped_with_pe_cycle": overlap,
                "left_a_input": a[step][pe_cycle - step] if step < cfg.a_rows and 0 <= pe_cycle - step < cfg.inner else 0,
                "top_b_input": b[pe_cycle - step][step] if step < cfg.b_cols and 0 <= pe_cycle - step < cfg.inner else 0,
            }

        serial_loads = [serial_word(0, step) for step in range(cfg.input_load_cycles)]
        for pe_cycle in range(cfg.pe_cycles - 1):
            serial_loads.append(serial_word(pe_cycle + 1, 0, pe_cycle))
            serial_loads.extend(serial_word(pe_cycle + 1, step) for step in range(1, cfg.input_load_cycles))
        bundle = {
            "description": "Buffered systolic-array matrix-multiply test vector",
            "shape": {"a_rows_m": cfg.a_rows, "shared_k": cfg.inner, "b_columns_n": cfg.b_cols},
            "fixed_point": {"operand_interpretation": "unsigned binary values", "a_input_width": cfg.a_width, "b_input_width": cfg.b_width, "product_width": cfg.product_width, "accumulator_width": cfg.accumulator_width, "output_width": cfg.output_width, "quantization": "least-significant output-width bits; unsigned modulo 2^output_width"},
            "schedule": {"initial_serial_fill_cycles": cfg.input_load_cycles, "pe_cycles": cfg.pe_cycles, "overlapped_first_loads": cfg.pe_cycles - 1, "output_down_shifts": cfg.a_rows, "serial_output_cycles_per_row": cfg.b_cols, "total_cycles": cfg.total_cycles},
            "matrix_a": a, "matrix_b": b, "expected_accumulator_matrix": full, "expected_output_matrix": quantized, "serial_input_schedule": serial_loads,
            "verilog_words_row_major": {"a": [f"{v:0{cfg.a_width}b}" for row in a for v in row], "b": [f"{v:0{cfg.b_width}b}" for row in b for v in row], "o": [f"{v:0{cfg.output_width}b}" for row in quantized for v in row], "accumulators": [f"{v:0{cfg.accumulator_width}b}" for row in full for v in row]},
            "output_drain_order": [{"down_shift": cfg.a_rows - row, "matrix_row": row, "serial_values": quantized[row]} for row in range(cfg.a_rows - 1, -1, -1)],
        }
        path_text, _ = QFileDialog.getSaveFileName(self, "Export systolic-array test vector", str(Path.cwd() / "systolic_test_vector.json"), "JSON files (*.json)")
        if not path_text: return
        try:
            Path(path_text).write_text(json.dumps(bundle, indent=2) + "\n", encoding="utf-8")
        except OSError as error:
            QMessageBox.critical(self, "Export failed", f"Could not write the test vector:\n{error}"); return
        QMessageBox.information(self, "Test vector exported", f"Saved input streams and expected output to:\n{path_text}")

    def _update_width_label(self) -> None:
        cfg = self.config(); a_max, b_max = (1 << cfg.a_width) - 1, (1 << cfg.b_width) - 1
        self.width_label.setText(
            f"A input: {cfg.a_width} bits (0…{a_max}); B input: {cfg.b_width} bits (0…{b_max}).\n"
            f"Product: {cfg.product_width} bits; accumulator: {cfg.accumulator_width} bits (max sum {cfg.inner * a_max * b_max}).\n"
            f"Schedule: initial {cfg.input_load_cycles}-cycle fill; then each of {cfg.pe_cycles} skewed PE cycles overlaps the first shift of its successor where available. Then {cfg.a_rows} down-shifts and {cfg.b_cols} serial output cycles/row.\n"
            f"Timeline total: {cfg.total_cycles} cycles. O retains the low {cfg.output_width} bits."
        )


def main() -> None:
    app = QApplication.instance() or QApplication(sys.argv)
    app.setApplicationName("Systolic Array Visualizer")
    window = SystolicArrayVisualizer(); window.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
