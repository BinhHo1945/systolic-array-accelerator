"""Entry point for the systolic-array visualizer."""

from pathlib import Path
import sys


def main() -> None:
    """Run the top-level application file when invoked as ``visualizer``."""
    project_root = Path(__file__).resolve().parents[2]
    sys.path.insert(0, str(project_root))
    from SystolicArrayVisualizer import main as application_main

    application_main()
