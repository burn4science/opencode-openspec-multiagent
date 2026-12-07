# Docling Examples

## Quick Start

### Parse a PDF Document

```python
from docling.document_converter import DocumentConverter

converter = DocumentConverter()
result = converter.convert("document.pdf")
doc = result.document

print(doc.export_to_markdown())
```

### Parse Markdown with Table Extraction

```python
from docling.document_converter import DocumentConverter
from docling.datamodel.pipeline_options import PdfPipelineOptions

options = PdfPipelineOptions(
    do_ocr=False,
    do_table_structure=True
)

converter = DocumentConverter(pdf_backend_options=options)
result = converter.convert("report.md")
doc = result.document

tables = []
for element in doc.iterate_items():
    if element.type == "table":
        tables.append(element.export_to_dataframe())
```

### Batch Parse Multiple Documents

```python
from docling.document_converter import DocumentConverter
from pathlib import Path

def batch_convert(input_dir, output_dir):
    input_path = Path(input_dir)
    output_path = Path(output_dir)
    output_path.mkdir(exist_ok=True)
    
    converter = DocumentConverter()
    
    for doc_file in input_path.glob('*'):
        result = converter.convert(str(doc_file))
        md = result.document.export_to_markdown()
        
        out_file = output_path / f"{doc_file.stem}.md"
        out_file.write_text(md)
```

## Common Patterns

### Extract Tables

```python
def extract_tables(doc_path):
    converter = DocumentConverter()
    result = converter.convert(doc_path)
    doc = result.document
    
    tables = []
    for element in doc.iterate_items():
        if element.type == "table":
            tables.append({
                'page': element.prov[0].page_no,
                'dataframe': element.export_to_dataframe(),
                'caption': getattr(element, 'caption', None)
            })
    
    return tables
```

### Parse Academic Paper

```python
def parse_academic_paper(pdf_path):
    converter = DocumentConverter()
    result = converter.convert(pdf_path)
    doc = result.document
    
    paper = {
        'title': None,
        'sections': [],
        'tables': [],
        'figures': []
    }
    
    for element in doc.iterate_items():
        if element.type == 'title':
            paper['title'] = element.text
        elif element.type == 'heading':
            paper['sections'].append({
                'title': element.text,
                'level': element.level
            })
        elif element.type == 'table':
            paper['tables'].append(element.export_to_dataframe())
    
    return paper
```

### Parse Markdown Report

```python
def parse_markdown_report(md_path):
    options = PdfPipelineOptions(
        do_ocr=False,
        do_table_structure=True
    )
    
    converter = DocumentConverter(pdf_backend_options=options)
    result = converter.convert(md_path)
    doc = result.document
    
    report = {
        'markdown': doc.export_to_markdown(),
        'text': doc.export_to_text(),
        'tables': [],
        'structure': []
    }
    
    for element in doc.iterate_items():
        if element.type == 'table':
            report['tables'].append({
                'dataframe': element.export_to_dataframe()
            })
        elif element.type in ('heading', 'paragraph'):
            report['structure'].append({
                'type': element.type,
                'text': element.text
            })
    
    return report
```

## Expected Output

### Output Format for Table Extraction

```python
{
  'tables': [
    {
      'page': 3,
      'dataframe': <pandas.DataFrame>,
      'caption': 'Table 1: Revenue breakdown',
      'rows': 10,
      'columns': 4
    }
  ],
  'status': 'success',
  'output_format': 'structured'
}
```

### Output Format for Markdown Source

```python
{
  'markdown': '# Report Title\n\n## Section\n\nContent...',
  'text': 'Plain text content...',
  'tables': [
    {
      'dataframe': <DataFrame>,
      'caption': 'Summary Table'
    }
  ],
  'structure': [
    {'type': 'heading', 'text': 'Section 1', 'level': 1},
    {'type': 'paragraph', 'text': 'Content...'}
  ],
  'status': 'success',
  'markdown_source': True,
  'pages': 12
}
```

### Output Format for Scanned Document (OCR)

```python
{
  'text': 'Extracted OCR text...',
  'tables': [...],
  'figures': [...],
  'status': 'success',
  'ocr_applied': True,
  'document_quality': 'scanned'
}
```
