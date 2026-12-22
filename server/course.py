import hashlib


def course_key(digest: str, map_id: str) -> str:
    return hashlib.sha256(f"race5:{digest}:{map_id}".encode()).hexdigest()
