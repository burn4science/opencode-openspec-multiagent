---
name: docling-parser
description: Generate structured output from complex documents (PDF, DOCX, Markdown, images) using IBM's docling - for table extraction, figure handling, OCR, multi-column layouts, etc. Never use for simple HTML pages, encrypted PDFs, or large files.
metadata:
  version: 1.4.0
  author: Stefan Grandl
license: "MIT"
---

# Document Parser Skill

## Prerequisites

### Required Tools

- **Python 3.12+** — docling requires modern Python
- **docling library** — Install with `uv add docling`
- **pandas** — Required for table DataFrame export
- **OpenCV** — Optional, for image processing enhancements

### Environment State

- **OCR support** — Install `docling[ocr]` for scanned documents
- **GPU acceleration** — CUDA/Metal enabled for faster processing (optional)
- **File paths** — Ensure document paths are accessible (no permissions issues)
- **Output directories** — Create `/output/` or specify valid paths for saved figures

### Credentials

- None required for local docling usage
- No API keys needed for standalone operation

---

## When to Use

Use this skill when:
- Parsing complex documents with tables, figures, or multi-column layouts
- Converting PDF, DOCX, PPTX, Markdown, or images to structured data
- Extracting tables as DataFrames or figures with captions
- Handling scanned documents requiring OCR
- Needing structured output (Markdown, JSON, dict) from documents
- Processing Markdown files with embedded tables, figures, or code blocks

**Trigger keywords:** "analyze document", "parse PDF", "extract tables", "convert DOCX", "OCR document", "structured document data"

**Never use when:**
- Parsing simple HTML pages (use `requests` + `BeautifulSoup` instead)
- Processing hand-written content without OCR preprocessing
- Working with encrypted PDFs (strip encryption first)
- Dealing with file sizes >100MB (consider chunking)
- Performing real-time parsing (consider caching or async)

---

## Instructions

### 1. Parse the Document

**Do:**
- Determine document format from extension (.pdf, .docx, .md, .png, .jpg, .html)
- Request document path if not provided
- Confirm extraction scope (tables, figures, sections, full content)
- Use `DocumentConverter()` with appropriate pipeline options for scanned docs or Markdown

**Avoid:**
- Assuming document format without confirmation
- Processing unsupported file types without warning
- Using OCR for Markdown (it's already text)

---

### 2. Expected Output

Structure output based on requested elements:

**Tables:**
```python
{
  'tables': [
    {
      'page': 3,
      'dataframe': <pandas DataFrame>,
      'caption': 'Table 1: Revenue breakdown'
    }
  ]
}
```

**Figures:**
```python
{
  'figures': [
    {
      'page': 2,
      'caption': 'Figure 1: System Architecture',
      'path': '/output/figure_1.png'  # if saved
    }
  ]
}
```

**Full Content:**
```python
{
  'markdown': '# Document Title\n\nContent...',
  'text': 'Plain text...',
  'structure': [
    {'type': 'heading', 'text': '...', 'level': 1},
    {'type': 'paragraph', 'text': '...'}
  ]
}
```

---

### 3. Handle OCR

**Do:**
- Enable `do_ocr = True` for scanned images (PDF, PNG, JPG)
- Set `do_table_structure = True` for tables in scanned docs

**Never:**
- Skip OCR for image-based documents
- Use default settings for scanned content
- Enable OCR for Markdown or text files (it's unnecessary)

---

### 4. Batch Processing

**Do:**
- Use `ThreadPoolExecutor` for multiple files
- Return status results (`success`/`error`) per file
- Log errors with file path and exception message

**Avoid:**
- Processing files sequentially without notice
- Ignoring file extension validation

---

## Config Flags

Use these config flags to control docling behavior. See [./templates/config.md](./templates/config.md) for full reference.

### Core Options

```python
from docling.document_converter import DocumentConverter

converter = DocumentConverter(
    allowed_formats=[InputFormat.PDF, InputFormat.DOCX, InputFormat.MD, InputFormat.IMAGE]
)
```

### PDF Pipeline Options

```python
from docling.datamodel.pipeline_options import PdfPipelineOptions

options = PdfPipelineOptions(
    do_ocr=True,                           # Enable OCR for scanned docs
    do_table_structure=True,               # Extract table structure
    images_scale=2.0,                      # Scale images for better OCR
    generate_page_images=True              # Generate page-level images
)

converter = DocumentConverter(pdf_backend_options=options)
```

### Accelerator Options

```python
from docling.datamodel.pipeline_options import AcceleratorOptions

options = PdfPipelineOptions(
    accelerator_options=AcceleratorOptions(
        device="cuda",                       # "cpu", "cuda", or "mps"
        allow_gpu=True,                      # Enable GPU if available
        allow_mps=True                       # Enable Metal for Apple Silicon
    )
)
```

---

## Expected Output Examples

### Input: "Parse annual_report.pdf and extract all tables"
```python
{
  'tables': [
    {
      'page': 3,
      'dataframe': <DataFrame with 5 rows, 4 columns>,
      'caption': 'Table 1: Income Statement',
      'rows': 5,
      'columns': 4
    }
  ],
  'markdown': '# Annual Report\n\n## Financial Overview\n\n...',
  'status': 'success',
  'pages': 12
}
```

### Input: "Extract figures and captions from document.pdf to /output/"
```python
{
  'figures': [
    {
      'page': 2,
      'caption': 'Figure 1: System Architecture',
      'path': '/output/figure_1.png',
      'width': 800,
      'height': 600
    }
  ],
  'status': 'success',
  'total_figures': 3
}
```

### Input: "Convert scanned.pdf with OCR enabled"
```python
{
  'text': 'OCR-processed content from page 1...',
  'tables': [
    {
      'page': 3,
      'dataframe': <DataFrame>,
      'ocr_quality': 'high'
    }
  ],
  'status': 'success',
  'ocr_applied': True,
  'pages_processed': 15
}
```

### Input: "Parse report.md and extract tables and sections"
```python
{
  'tables': [
    {
      'dataframe': <DataFrame with 3 rows, 2 columns>,
      'caption': 'Summary Table'
    }
  ],
  'structure': [
    {'type': 'heading', 'text': 'Introduction', 'level': 1},
    {'type': 'paragraph', 'text': 'This report covers...'},
    {'type': 'code', 'text': 'def calculate(): ...'}
  ],
  'status': 'success',
  'markdown_source': True,
  'pages': 1
}
```

---

## Domain Knowledge

### Supported Formats

| Format | Extensions | Notes |
|--------|------------|-------|
| PDF | .pdf | Native + scanned (with OCR) |
| Word | .docx | Full structure |
| PowerPoint | .pptx | Slides as sections |
| Markdown | .md | Lightweight, preserve structure |
| Images | .png, .jpg | OCR + layout |
| HTML | .html | Structure preserved |

### Basic Usage Pattern

```python
from docling.document_converter import DocumentConverter

converter = DocumentConverter()
result = converter.convert("document.pdf")
doc = result.document

markdown = doc.export_to_markdown()
json_data = doc.export_to_dict()
```

### Key Methods

- `doc.export_to_markdown()` — Markdown with formatting
- `doc.export_to_text()` — Plain text
- `doc.export_to_dict()` — Full structured JSON
- `doc.iterate_items()` — Iterate elements (title, heading, paragraph, table, picture, code)

---

## Common Patterns

### Extract All Tables

**Input:** "Extract tables from report.pdf"

**Do:**
1. Convert document
2. Iterate elements, filter `element.type == "table"`
3. Export each table as DataFrame
4. Return list with page, dataframe, caption

**Avoid:** Assuming table location — always iterate.

### Parse Academic Paper

**Input:** "Parse paper.pdf, extract title, abstract, sections, tables"

**Do:**
- Track section state during iteration
- Collect figure/element type by name patterns
- Return structured dict with sections as nested content

### Contract Analysis

**Input:** "Parse agreement.pdf, extract dates, amounts, clauses"

**Do:**
- Export full text first
- Use regex for dates/amounts
- Parse heading elements as clause boundaries

### Parse Markdown Report

**Input:** "Parse report.md, extract tables and structure"

**Do:**
- Convert with `do_ocr=False`
- Parse table elements from Markdown syntax
- Extract code blocks and headings
- Return structured content

---

## Limitations

**Do:**
- Warn about file size limits (>100MB may need chunking)
- Note OCR accuracy varies with image quality
- Mention encrypted PDFs are unsupported

**Never:**
- Promise 100% table accuracy without review
- Process hand-written content without pre-scanning
- Ignore PDF encryption warnings

---

## Resources

- [docling GitHub](https://github.com/DS4SD/docling)
- [Documentation](https://ds4sd.github.io/docling/)
- [Configuration Reference](./templates/config.md)
- [Examples Reference](./templates/examples.md)
