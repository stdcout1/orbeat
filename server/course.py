import hashlib


def course_key(digest: str, map_id: str) -> str:
    return hashlib.sha256(f"race4:{digest}:{map_id}".encode()).hexdigest()
