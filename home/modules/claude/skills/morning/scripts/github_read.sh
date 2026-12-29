# Read-only GitHub digest. Usage: github_read.sh YYYY-MM-DDTHH:MM:SSZ
set -u
since=${1:?start of the time window}
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
g() { timeout 60 gh "$@" 2>&1; }

# find_items QUERY: issues and PRs that match a GitHub search query, one per line.
find_items() {
  g api graphql -f q="$1 sort:updated-desc" -f query='
query($q: String!) { search(query: $q, type: ISSUE, first: 50) { nodes {
  ... on Issue { kind: __typename number title url updatedAt state author { login } repository { nameWithOwner } }
  ... on PullRequest { kind: __typename number title url updatedAt state author { login } repository { nameWithOwner } } } } }' \
  --jq '.data.search.nodes[] | "\(.kind) \(.state) \(.repository.nameWithOwner)#\(.number) [\(.updatedAt)] \(.author.login): \(.title) \(.url)"'
}

{
echo "## lean4-triage, assigned"
g issue list -R leanprover/lean4-triage --assignee @me --limit 50 --json number,title,updatedAt,url,body \
  --jq '.[] | "#\(.number) [\(.updatedAt)] \(.title) \(.url)\n  \(.body[0:1500] | gsub("\\s+"; " "))"'
} > "$tmp/00" &

{
echo "## leanprover, assigned"
find_items "is:issue is:open org:leanprover -repo:leanprover/lean4-triage assignee:@me"
} > "$tmp/01" &

{
echo "## lean4 issues on his subjects"
find_items "repo:leanprover/lean4 is:issue updated:>=$since (vcgen OR mvcgen OR SymM OR \"Std.WP\" OR \"do notation\")"
} > "$tmp/02" &

{
echo "## review requests"
find_items "is:pr is:open review-requested:@me"
} > "$tmp/03" &

{
echo "## mentions"
for k in issue pr; do
  find_items "is:$k mentions:@me -author:@me -author:app/downstream-lean4 updated:>=$since"
done
} > "$tmp/04" &

{
echo "## his open PRs, changed in the window"
g api graphql -f q="is:pr is:open author:@me updated:>=$since" -f query='
query($q: String!) { search(query: $q, type: ISSUE, first: 40) { nodes { ... on PullRequest {
  number title url isDraft mergeable reviewDecision repository { nameWithOwner }
  commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
  reviews(last: 5) { nodes { author { login } state submittedAt body } }
  comments(last: 5) { nodes { author { login } createdAt body } } } } } }' \
  --jq '.data.search.nodes[] | {pr: "\(.repository.nameWithOwner)#\(.number)", title, url, isDraft, mergeable, reviewDecision,
    ci: .commits.nodes[0].commit.statusCheckRollup.state,
    reviews: [.reviews.nodes[] | select(.submittedAt >= "'"$since"'") | {by: .author.login, state, body: .body[0:300]}],
    comments: [.comments.nodes[] | select(.createdAt >= "'"$since"'") | {by: .author.login, body: .body[0:300]}]}'
} > "$tmp/05" &

for r in leanprover-community/iris-lean AeneasVerif/kraken cajal-technologies/talos; do
{
  echo "## $r"
  for k in issue pr; do find_items "repo:$r is:$k updated:>=$since"; done
  g api "repos/$r/commits?since=$since&per_page=30" \
    --jq '.[] | "commit \(.commit.author.name): \(.commit.message | split("\n")[0]) \(.html_url)"'
  g api "repos/$r/releases?per_page=3" --jq ".[] | select(.published_at >= \"$since\") | \"release \(.tag_name) \(.html_url)\""
} > "$tmp/repo-${r##*/}" &
done

wait
cat "$tmp"/*
