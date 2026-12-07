# Docling Configuration Reference

## Core Options

```python
from docling.document_converter import DocumentConverter
from docling.datamodel.base_models import InputFormat

converter = DocumentConverter(
    allowed_formats=[
        InputFormat.PDF,
        InputFormat.DOCX,
        InputFormat.PPTX,
        InputFormat.MD,
        InputFormat.IMAGE,
        InputFormat.HTML
    ]
)
```

## PDF Pipeline Options

```python
from docling.datamodel.pipeline_options import PdfPipelineOptions

options = PdfPipelineOptions(
    do_ocr=True,                              # Enable OCR for scanned docs
    do_table_structure=True,                  # Extract table structure
    table_structure_options.do_cell_matching=True,  # Match text to cells
    images_scale=2.0,                         # Scale images for OCR (default: 2.0)
    generate_page_images=True,                # Generate page-level images
    generate_table_images=False,              # Extract table images
    generate_picture_images=False             # Extract picture images
)
```

## Accelerator Options

```python
from docling.datamodel.pipeline_options import AcceleratorOptions

options = PdfPipelineOptions(
    accelerator_options=AcceleratorOptions(
        device="cpu",                         # "cpu", "cuda", or "mps"
        allow_gpu=True,                       # Enable GPU if available
        allow_mps=True                        # Enable Metal for Apple Silicon
    )
)
```

## Recommended Config by Document Type

### Scanned PDF

```python
options = PdfPipelineOptions(
    do_ocr=True,
    do_table_structure=True,
    images_scale=2.0
)
```

### Native PDF (no OCR needed)

```python
options = PdfPipelineOptions(
    do_ocr=False,
    do_table_structure=True
)
```

### Markdown File

```python
options = PdfPipelineOptions(
    do_ocr=False,
    do_table_structure=True
)
```

### Image (PNG/JPG)

```python
options = PdfPipelineOptions(
    do_ocr=True,
    images_scale=2.0
)
```
