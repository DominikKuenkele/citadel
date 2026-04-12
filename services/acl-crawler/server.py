"""
ACL Anthology gRPC microservice.

Serves collection-oriented ACLService RPCs by wrapping the acl-anthology Python package.
The generated stubs (acl_pb2, acl_pb2_grpc) are placed in /app/gen/ by the
Dockerfile build step.

The ACL Anthology library is synchronous and clones a git repo on first call
(~500 MB). The data is cached in ANTHOLOGY_PATH (default /root/.acl-anthology).
"""
import asyncio
import logging
import os
import re
import subprocess
import sys
from concurrent import futures
from datetime import datetime, date, timezone
from typing import Dict, List, Optional

# Generated protobuf stubs are placed in /app/gen/ during Docker build.
sys.path.insert(0, "/app/gen")
import acl_pb2           # noqa: E402
import acl_pb2_grpc      # noqa: E402

import grpc              # noqa: E402
from google.protobuf import timestamp_pb2  # noqa: E402

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

_ANTHOLOGY_PATH = os.getenv("ANTHOLOGY_PATH", "/root/.acl-anthology")
_anthology = None

# Display names for ACL venue IDs (used when venue_scores map doesn't cover the ID).
_VENUE_DISPLAY: Dict[str, str] = {
    "acl": "ACL", "emnlp": "EMNLP", "naacl": "NAACL",
    "tacl": "Transactions of the ACL", "cl": "Computational Linguistics",
    "eacl": "EACL", "coling": "COLING", "aacl": "AACL-IJCNLP",
    "ijcnlp": "IJCNLP", "lrec": "LREC",
    "findings": "Findings of ACL", "findings-acl": "Findings of ACL",
    "findings-emnlp": "Findings of EMNLP", "findings-naacl": "Findings of NAACL",
    "findings-eacl": "Findings of EACL", "findings-coling": "Findings of COLING",
    "findings-aacl": "Findings of AACL",
    "conll": "CoNLL", "starsem": "*SEM", "sigdial": "SIGDIAL",
    "semeval": "SemEval", "wmt": "WMT",
    "acl-srw": "ACL SRW", "naacl-srw": "NAACL SRW",
    "eacl-srw": "EACL SRW", "emnlp-srw": "EMNLP SRW",
}

_COLLECTION_ID_RE = re.compile(r"(\d{4}\.[a-z0-9-]+)")


def _get_anthology():
    global _anthology
    if _anthology is None:
        from acl_anthology import Anthology
        logger.info("Initialising ACL Anthology (may clone data repo on first call) …")
        _anthology = Anthology.from_repo(path=_ANTHOLOGY_PATH)
        logger.info("ACL Anthology data loaded.")
    return _anthology


def _get_source_revision() -> Optional[str]:
    try:
        out = subprocess.check_output(
            ["git", "-C", _ANTHOLOGY_PATH, "rev-parse", "HEAD"],
            text=True,
            stderr=subprocess.DEVNULL,
        )
        rev = out.strip()
        return rev or None
    except Exception:
        return None


def _refresh_source() -> Optional[str]:
    try:
        subprocess.check_call(
            ["git", "-C", _ANTHOLOGY_PATH, "pull", "--ff-only"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except Exception as exc:
        logger.warning("ACL source refresh failed: %s", exc)
    return _get_source_revision()


def _collection_display(slug: str) -> str:
    base = slug.split("-")[0].lower()
    if slug in _VENUE_DISPLAY:
        return _VENUE_DISPLAY[slug]
    if base in _VENUE_DISPLAY:
        return _VENUE_DISPLAY[base]
    return slug.upper()


def _iter_collections(anthology, venue_scores: Dict[str, float]):
    current_year = datetime.now().year
    valid_years = {str(y) for y in range(1950, current_year + 1)}

    for col_id, collection in anthology.collections.items():
        parts = col_id.split(".", 1)
        if len(parts) < 2:
            continue
        col_year, col_venue_slug = parts[0], parts[1]
        if col_year not in valid_years:
            continue
        yield col_id, int(col_year), col_venue_slug, collection


def _count_collection_papers(collection) -> int:
    count = 0
    for volume in collection.volumes():
        for paper in volume.papers():
            if paper.is_frontmatter or paper.is_deleted:
                continue
            count += 1
    return count


def _to_collection_proto(col_id: str, year: int, slug: str, collection) -> acl_pb2.ACLCollection:
    return acl_pb2.ACLCollection(
        id=col_id,
        year=year,
        venue_slug=slug,
        venue_display=_collection_display(slug),
        paper_count=_count_collection_papers(collection),
    )


def _extract_changed_collection_ids(since_revision: str) -> set[str]:
    if not since_revision:
        return set()

    try:
        out = subprocess.check_output(
            ["git", "-C", _ANTHOLOGY_PATH, "diff", "--name-only", f"{since_revision}..HEAD"],
            text=True,
            stderr=subprocess.DEVNULL,
        )
    except Exception as exc:
        logger.warning("ACL changed-collections diff failed: %s", exc)
        return set()

    ids: set[str] = set()
    for line in out.splitlines():
        m = _COLLECTION_ID_RE.search(line.lower())
        if m:
            ids.add(m.group(1))
    return ids


def _paper_to_proto(paper, col_venue_slug: str, venue_scores: Dict[str, float], seen: set[str]) -> Optional[acl_pb2.ACLPaper]:
    full_id = paper.full_id
    if full_id in seen:
        return None
    seen.add(full_id)

    pub_date = None
    date_precision = "day"
    if paper.year:
        try:
            pub_date = datetime(int(paper.year), 1, 1, tzinfo=timezone.utc)
            date_precision = "year"
        except (ValueError, TypeError):
            pass
    if paper.month and pub_date:
        months = {
            "january": 1, "february": 2, "march": 3, "april": 4,
            "may": 5, "june": 6, "july": 7, "august": 8,
            "september": 9, "october": 10, "november": 11, "december": 12,
        }
        month = months.get(str(paper.month).lower())
        if month:
            pub_date = datetime(pub_date.year, month, 1, tzinfo=timezone.utc)
            date_precision = "month"

    title = str(paper.title).strip() if paper.title else ""
    if not title:
        return None

    venue_ids = list(paper.venue_ids)
    venue_name, tier, is_peer_reviewed = _resolve_venue(
        venue_ids if venue_ids else [col_venue_slug], venue_scores
    )

    authors_list = []
    for a in (paper.authors or []):
        name = _extract_author_name(a)
        if name:
            authors_list.append(name)
    authors_str = ", ".join(authors_list) if authors_list else None

    doi = getattr(paper, "doi", None)
    if doi:
        doi = str(doi).strip() or None

    abstract = getattr(paper, "abstract", None)
    if abstract:
        abstract = str(abstract).strip().replace("\n", " ") or None

    p = acl_pb2.ACLPaper(
        id=f"acl:{full_id}",
        title=title,
        url=f"https://aclanthology.org/{full_id}",
        date_precision=date_precision,
        venue_tier=tier,
        is_peer_reviewed=is_peer_reviewed,
    )
    if abstract:
        p.abstract = abstract
    if authors_str:
        p.authors = authors_str
    if pub_date:
        p.published_date.CopyFrom(_dt_to_proto(pub_date))
    if doi:
        p.doi = doi
    if venue_name:
        p.venue = venue_name
        p.venue_normalized = venue_name.lower()[:60]

    return p


def _fetch_one_collection(anthology, collection_id: str, venue_scores: Dict[str, float], max_papers: int) -> tuple[Optional[acl_pb2.ACLCollection], List[acl_pb2.ACLPaper]]:
    normalized_id = str(collection_id).strip()
    collection = anthology.collections.get(normalized_id)
    resolved_id = normalized_id
    if collection is None:
        lowered = normalized_id.lower()
        for key in anthology.collections.keys():
            if str(key).lower() == lowered:
                resolved_id = str(key)
                collection = anthology.collections.get(resolved_id)
                break
    if collection is None:
        return None, []

    parts = resolved_id.split(".", 1)
    if len(parts) < 2:
        return None, []
    col_year, col_venue_slug = parts[0], parts[1]

    out: List[acl_pb2.ACLPaper] = []
    seen = set()
    cap = max_papers if max_papers > 0 else 1000000

    for volume in collection.volumes():
        if len(out) >= cap:
            break
        for paper in volume.papers():
            if paper.is_frontmatter or paper.is_deleted:
                continue
            if len(out) >= cap:
                break
            p = _paper_to_proto(paper, col_venue_slug, venue_scores, seen)
            if p is not None:
                out.append(p)

    return _to_collection_proto(resolved_id, int(col_year), col_venue_slug, collection), out


def _resolve_venue(venue_ids: List[str], venue_scores: Dict[str, float]):
    """Return (venue_name, tier, is_peer_reviewed) from a paper's venue_ids."""
    best_tier = 0.1
    best_key: Optional[str] = None
    for vid in venue_ids:
        lower = vid.lower()
        score = venue_scores.get(lower)
        matched_key = lower if score is not None else None
        if score is None:
            for key in sorted(venue_scores, key=len, reverse=True):
                if lower == key or lower.startswith(key + "-"):
                    score = venue_scores[key]
                    matched_key = key
                    break
        if score is not None and score > best_tier:
            best_tier = score
            best_key = matched_key
    if best_key:
        name = _VENUE_DISPLAY.get(best_key, best_key.upper())
        return name, best_tier, best_tier >= 0.4
    if venue_ids:
        return venue_ids[0].upper(), 0.3, True
    return None, 0.1, False


def _dt_to_proto(dt) -> Optional[timestamp_pb2.Timestamp]:
    if dt is None:
        return None
    if isinstance(dt, date) and not isinstance(dt, datetime):
        dt = datetime(dt.year, dt.month, 1, tzinfo=timezone.utc)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    ts = timestamp_pb2.Timestamp()
    ts.FromDatetime(dt)
    return ts


def _extract_author_name(author_obj) -> Optional[str]:
    if author_obj is None:
        return None

    def _from_name_like(value) -> Optional[str]:
        if value is None:
            return None
        if isinstance(value, str):
            text = value.strip()
            return text or None

        for first_attr, last_attr in (("first", "last"), ("first_name", "last_name"), ("given", "family")):
            first = getattr(value, first_attr, None)
            last = getattr(value, last_attr, None)
            parts = [str(part).strip() for part in (first, last) if part and str(part).strip()]
            if parts:
                return " ".join(parts)

        for meth in ("as_first_last", "as_full"):
            fn = getattr(value, meth, None)
            if callable(fn):
                text = str(fn()).strip()
                if text:
                    return text

        text = str(value).strip()
        if text and not text.startswith("Name("):
            return text

        return None

    for attr in ("name", "full_name", "display_name"):
        val = getattr(author_obj, attr, None)
        text = _from_name_like(val)
        if text:
            return text

    return _from_name_like(author_obj)


class ACLServicer(acl_pb2_grpc.ACLServiceServicer):
    def ListCollections(self, request, context):
        anthology = _get_anthology()
        venue_scores: Dict[str, float] = dict(request.venue_scores)
        revision = _get_source_revision()

        collections = [_to_collection_proto(col_id, year, slug, collection) for col_id, year, slug, collection in _iter_collections(anthology, venue_scores)]
        collections.sort(key=lambda c: (c.year, c.id))

        resp = acl_pb2.ListACLCollectionsResponse(collections=collections)
        if revision:
            resp.source_revision = revision
        return resp

    def ListChangedCollections(self, request, context):
        anthology = _get_anthology()
        venue_scores: Dict[str, float] = dict(request.venue_scores)
        if request.refresh_source:
            revision = _refresh_source()
        else:
            revision = _get_source_revision()

        all_collections = {
            col_id: _to_collection_proto(col_id, year, slug, collection)
            for col_id, year, slug, collection in _iter_collections(anthology, venue_scores)
        }

        changed_ids = set()
        since_revision = request.since_revision if request.HasField("since_revision") else ""
        if since_revision:
            changed_ids = _extract_changed_collection_ids(since_revision)

        if not since_revision or not changed_ids:
            # First run or unsupported diff shape: fallback to full set.
            out = sorted(all_collections.values(), key=lambda c: (c.year, c.id))
        else:
            out = [all_collections[col_id] for col_id in sorted(changed_ids) if col_id in all_collections]

        resp = acl_pb2.ListChangedACLCollectionsResponse(collections=out)
        if revision:
            resp.source_revision = revision
        return resp

    def FetchCollection(self, request, context):
        anthology = _get_anthology()
        venue_scores: Dict[str, float] = dict(request.venue_scores)
        max_papers = int(request.max_papers) if request.max_papers > 0 else 0

        collection, papers = _fetch_one_collection(anthology, request.collection_id, venue_scores, max_papers)
        if collection is None:
            context.abort(grpc.StatusCode.NOT_FOUND, f"collection {request.collection_id} not found")

        resp = acl_pb2.FetchACLCollectionResponse(collection=collection, papers=papers)
        revision = _get_source_revision()
        if revision:
            resp.source_revision = revision
        return resp

    def ReloadCollection(self, request, context):
        if request.refresh_source:
            _refresh_source()

        anthology = _get_anthology()
        venue_scores: Dict[str, float] = dict(request.venue_scores)
        max_papers = int(request.max_papers) if request.max_papers > 0 else 0

        collection, papers = _fetch_one_collection(anthology, request.collection_id, venue_scores, max_papers)
        if collection is None:
            context.abort(grpc.StatusCode.NOT_FOUND, f"collection {request.collection_id} not found")

        resp = acl_pb2.ReloadACLCollectionResponse(collection=collection, papers=papers)
        revision = _get_source_revision()
        if revision:
            resp.source_revision = revision
        return resp

def serve():
    port = os.getenv("ACL_PORT", "50052")
    server = grpc.server(futures.ThreadPoolExecutor(max_workers=2))
    acl_pb2_grpc.add_ACLServiceServicer_to_server(ACLServicer(), server)
    server.add_insecure_port(f"[::]:{port}")
    server.start()
    logger.info("ACL Crawler gRPC server listening on port %s", port)
    server.wait_for_termination()


if __name__ == "__main__":
    serve()
