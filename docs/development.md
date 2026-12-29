# 개발·릴리스

[← README](../README.md)

## 테스트

```bash
make test       # 실제 서버·SSO·openvpn·sudo 없이: 가짜 서버로 전체 흐름 + 정책 판정 + 래퍼 허용 목록
```

PR 을 올리거나 `main` 에 머지하면 GitHub 이 macOS 에서 같은 테스트를 돌립니다. 릴리스는 `main` 의 테스트가 통과한 뒤에 냅니다.

## 릴리스

1. `bin/secure-access` 의 `VERSION` 을 올린 PR 을 `main` 에 머지합니다.
2. `main` 에서 같은 번호로 릴리스를 냅니다: `gh release create v0.2.0 --target main --generate-notes`

`make update` 는 정식 릴리스(`vX.Y.Z` 태그)만 받습니다. `main` 에만 있는 변경은 릴리스를 내야 사용자에게 갑니다.

## 관련 문서

- [보안 점검 및 개선 내역](security-review.md)
- [개선점 분석 및 진행 내역](improvements.md)
