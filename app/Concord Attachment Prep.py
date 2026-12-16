import json
import os
import shutil
import sys
import tempfile
from pathlib import Path
from uuid import uuid4


IMAGE = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".tif", ".tiff"}
TEXT = {".txt", ".md", ".csv", ".tsv", ".json", ".log", ".xml", ".yaml", ".yml"}
AUDIO = {".mp3", ".wav", ".m4a", ".ogg", ".flac", ".aac", ".opus"}
MAX_TEXT = 30_000


def save_image(image, destination):
    from PIL import Image, ImageOps

    image = ImageOps.exif_transpose(image)
    image.thumbnail((1800, 1800))
    rgba = image.convert("RGBA")
    white = Image.new("RGB", rgba.size, "white")
    white.paste(rgba, mask=rgba.getchannel("A"))
    white.save(destination, quality=86)


def read_text(source):
    content = source.read_bytes()
    if content.startswith((b"\xff\xfe", b"\xfe\xff")):
        return content.decode("utf-16")
    if b"\x00" in content[:4096]:
        raise ValueError("O arquivo não parece conter texto.")
    try:
        return content.decode("utf-8-sig")
    except UnicodeDecodeError:
        return content.decode("cp1252", errors="replace")


def read_pdf(source, folder):
    import fitz
    from PIL import Image

    with fitz.open(source) as document:
        if document.needs_pass:
            raise ValueError("Abra e salve uma cópia do PDF sem senha.")
        if len(document) > 20:
            raise ValueError("Separe o PDF em arquivos de até 20 páginas.")
        pages = [page.get_text().strip() for page in document]
        # Show scans first, then include the first two pages for layout and figures.
        selected = dict.fromkeys([i for i, page in enumerate(pages) if len(page) < 40] + list(range(min(2, len(pages)))))
        pictures = []
        for index in sorted(list(selected)[:4]):
            page = document[index]
            scale = min(2, 1800 / max(page.rect.width, page.rect.height))
            pixels = page.get_pixmap(matrix=fitz.Matrix(scale, scale), alpha=False)
            name = f"page-{index + 1}.jpg"
            save_image(Image.frombytes("RGB", (pixels.width, pixels.height), pixels.samples), folder / name)
            pictures.append(name)
    text = "\n\n".join(f"Página {index + 1}\n{page}" for index, page in enumerate(pages) if page)
    note = "As imagens do PDF representam as páginas indicadas. Nas demais páginas, só há conteúdo quando foi possível extrair texto."
    return text, pictures, note


def transcribe(source):
    import av
    from faster_whisper import WhisperModel

    with av.open(str(source)) as audio:
        if not audio.streams.audio:
            raise ValueError("O arquivo não tem uma faixa de áudio.")
        if audio.duration is None or audio.duration / av.time_base > 300:
            raise ValueError("Use um arquivo de áudio com duração de até 5 minutos.")
    try:
        model = WhisperModel("base", device="cpu", compute_type="int8", local_files_only=True)
    except Exception as error:
        raise ValueError("O modelo local de transcrição Whisper Base não está disponível.") from error
    segments, _ = model.transcribe(str(source), beam_size=3, vad_filter=True)
    text = " ".join(segment.text.strip() for segment in segments)
    if not text:
        raise ValueError("A transcrição local não encontrou fala no áudio.")
    return text


def prepare(source, staging):
    suffix = source.suffix.lower()
    if suffix not in TEXT | IMAGE | AUDIO | {".pdf"}:
        raise ValueError("Formato não aceito. Escolha um arquivo de texto, imagem, PDF ou áudio.")
    if not 0 < source.stat().st_size <= 25 * 1024 * 1024:
        raise ValueError("O arquivo deve ter conteúdo e ocupar até 25 MB.")
    identifier = uuid4().hex
    folder = staging / identifier
    folder.mkdir()
    original = folder / ("original" + suffix)
    shutil.copyfile(source, original)
    text, images, note = "", [], ""
    if suffix in TEXT:
        text = read_text(original)
    elif suffix in IMAGE:
        from PIL import Image

        with Image.open(original) as image:
            save_image(image, folder / "image.jpg")
        images = ["image.jpg"]
    elif suffix == ".pdf":
        text, images, note = read_pdf(original, folder)
    else:
        text = transcribe(original)
        note = "Transcrição local da fala no áudio."
    if len(text) > MAX_TEXT:
        raise ValueError("O texto extraído ultrapassa 30 mil caracteres. Divida o arquivo em partes.")
    if not text.strip() and not images:
        raise ValueError("O arquivo não tem conteúdo legível.")
    (folder / "content.json").write_text(json.dumps({"text": text, "images": images, "note": note}), encoding="utf-8")
    return {"id": identifier, "name": source.name}


def main(request):
    os.environ["HF_HUB_OFFLINE"] = "1"
    if "recording" in request:
        try:
            return {"text": transcribe(Path(request["recording"]))}
        except ImportError as error:
            raise ValueError(f"Falta uma dependência de transcrição local ({error.name}).") from error
    root = Path(request["directory"]) / "attachments"
    root.mkdir(exist_ok=True, parents=True)
    files = []
    with tempfile.TemporaryDirectory(dir=root, prefix="preparing-") as directory:
        staging = Path(directory)
        for filename in request["files"]:
            source = Path(filename)
            try:
                files.append(prepare(source, staging))
            except ImportError as error:
                raise ValueError(f"{source.name} — Falta uma dependência Python local ({error.name}).") from error
            except Exception as error:
                raise ValueError(f"{source.name} — {error}") from error
        for item in files:
            (staging / item["id"]).rename(root / item["id"])
    return {"attachments": files}


if __name__ == "__main__":
    try:
        result = main(json.loads(sys.stdin.buffer.read().decode("utf-8")))
    except Exception as error:
        result = {"error": str(error)}
    print(json.dumps(result))
