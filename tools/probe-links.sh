#!/usr/bin/env bash
# 공유 링크가 앱과 같은 순서의 요청으로 읽히는지 확인한다. 앱의 LinkImport 가 깨졌다 싶으면 이것부터 돌린다.
# 사용: tools/probe-links.sh <공유 링크>
# 목록 장수와 첫 파일 원본의 크기를 찍는다. 원본은 앞 64KB 만 받는다.
set -euo pipefail
link="$1"
UA="Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
final=$(curl -sSL -A "$UA" -o /dev/null -w '%{url_effective}' "$link")
echo "최종 주소: $final"

case "$final" in
*drive.google.com*)
  id=$(echo "$final" | sed -nE 's#.*/folders/([A-Za-z0-9_-]+).*#\1#p')
  curl -sSL -A "$UA" -o "$tmp/f.html" "https://drive.google.com/embeddedfolderview?id=$id"
  ids=$(grep -oE 'file/d/[A-Za-z0-9_-]+' "$tmp/f.html" | cut -d/ -f3 | awk '!s[$0]++')
  echo "구글: $(echo "$ids" | grep -c .)장"
  first=$(echo "$ids" | head -1)
  curl -sSL -r 0-65535 -o /dev/null -w '첫 원본: %{http_code} %{content_type}\n' "https://drive.usercontent.google.com/download?id=$first&export=download"
  ;;
*mybox.naver.com*)
  sk=$(echo "$final" | sed -nE 's#.*shareKey=([^&]+).*#\1#p')
  H=(--compressed -A "$UA" -H "Referer: https://mybox.naver.com/" -c "$tmp/cj" -b "$tmp/cj")
  curl -sS "${H[@]}" -o "$tmp/p.json" "https://api.mybox.naver.com/service/v2/link/property?shareKey=$sk"
  rk=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['result']['resourceKey'])" "$tmp/p.json")
  curl -sS "${H[@]}" -o "$tmp/l.json" "https://api.mybox.naver.com/service/link/folder/list?shareKey=$sk&resourceKey=$rk&startNum=0&pagingRow=200&sort=create&order=desc"
  python3 -c "import json,sys;r=json.load(open(sys.argv[1]))['result'];print('네이버:',r['totalCount'],'항목')" "$tmp/l.json"
  fk=$(python3 -c "import json,sys;print([x for x in json.load(open(sys.argv[1]))['result']['list'] if x['resourceType']=='file'][0]['resourceKey'])" "$tmp/l.json")
  curl -sS "${H[@]}" -r 0-65535 -o /dev/null -w '첫 원본: %{http_code} %{content_type}\n' "https://files.mybox.naver.com/file/download.api?resourceKey=$fk&linkAction=true&svcType=WEB"
  ;;
*amazon.*)
  host=$(echo "$final" | sed -nE 's#https://([^/]+)/.*#\1#p')
  sid=$(echo "$final" | sed -nE 's#.*/share/([A-Za-z0-9_-]+).*#\1#p')
  q="shareId=$sid&resourceVersion=V2&ContentType=JSON"
  root=$(curl -sS --compressed -A "$UA" "https://$host/drive/v1/shares/$sid?$q" | python3 -c "import json,sys;print(json.load(sys.stdin)['nodeInfo']['id'])")
  coll=$(curl -sS --compressed -A "$UA" "https://$host/drive/v1/nodes/$root/children?asset=ALL&limit=1&searchOnFamily=true&offset=0&$q" | python3 -c "import json,sys;print(json.load(sys.stdin)['data'][0]['id'])")
  f='kind%3A(FILE*+OR+FOLDER*)+AND+contentProperties.contentType%3A(image*+OR+video*)+AND+status%3A(AVAILABLE*)'
  curl -sS --compressed -A "$UA" -o "$tmp/c.json" "https://$host/drive/v1/nodes/$coll/children?asset=ALL&filters=$f&limit=200&offset=0&searchOnFamily=true&$q"
  python3 -c "import json,sys;d=json.load(open(sys.argv[1]));print('아마존:',d['count'],'장')" "$tmp/c.json"
  n=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['data'][0]['id'])" "$tmp/c.json")
  curl -sSL -A "$UA" -r 0-65535 -o /dev/null -w '첫 원본: %{http_code} %{content_type}\n' "https://$host/drive/v1/nodes/$n/contentRedirection?shareId=$sid&download=true"
  ;;
*) echo "모르는 링크"; exit 1 ;;
esac
