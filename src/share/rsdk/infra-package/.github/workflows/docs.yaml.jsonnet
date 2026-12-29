function(
    target,
    devenv_flake,
) std.manifestYamlDoc(
    {
        name: "Deploy documentation",
        on: {
            workflow_dispatch: {},
            merge_group: {},
            push: {
                branches: [
                    "main",
                ],
                paths: [
                    "docs/**",
                    "theme/**",
                    "po/**",
                    "book.toml",
                    ".github/workflows/docs.yaml",
                ],
            },
            pull_request: {
                paths: [
                    "docs/**",
                    "theme/**",
                    "po/**",
                    "book.toml",
                    ".github/workflows/docs.yaml",
                ],
            },
        },
        permissions: {},
        concurrency: {
            group: "${{ github.workflow }}-${{ github.ref }}",
            "cancel-in-progress": true,
        },
        jobs: {
            "check-mdbook": {
                "runs-on": "ubuntu-latest",
                "timeout-minutes": 10,
                outputs: {
                    has_book: "${{ steps.check.outputs.has_book }}",
                },
                steps: [
                    {
                        name: "Checkout",
                        uses: "actions/checkout@v7",
                    },
                    {
                        name: "Check for book.toml",
                        id: "check",
                        shell: "bash",
                        run: |||
                            if [ -f book.toml ]; then
                                echo "has_book=true" >> "$GITHUB_OUTPUT"
                            else
                                echo "has_book=false" >> "$GITHUB_OUTPUT"
                                echo "book.toml not found; skipping documentation build."
                            fi
                        |||,
                    },
                ],
            },
            "build-doc": {
                needs: "check-mdbook",
                "if": "needs.check-mdbook.outputs.has_book == 'true'",
                "runs-on": "ubuntu-latest",
                "timeout-minutes": 30,
                permissions: {
                    pages: "write",
                    "id-token": "write",
                },
                steps: [
                    {
                        name: "Checkout",
                        uses: "actions/checkout@v7",
                        with: {
                            "fetch-depth": 0,
                        },
                    },
                    {
                        name: "Install Nix",
                        uses: "cachix/install-nix-action@v32",
                    },
                    {
                        name: "Use cachix",
                        uses: "cachix/cachix-action@v18",
                        with: {
                            name: "devenv",
                        },
                    },
                    {
                        name: "Install devenv.sh",
                        run: "nix profile add " + devenv_flake,
                    },
                    {
                        name: "Build",
                        shell: "bash",
                        run: |||
                            devenv shell mdbook build
                            for po_lang in zh-CN
                            do
                                POT_CREATION_DATE=$(grep --max-count 1 '^"POT-Creation-Date:' po/$po_lang.po | sed -E 's/".*: (.*)\\n"/\1/')
                                if [[ $POT_CREATION_DATE == "" ]]; then
                                    POT_CREATION_DATE=now
                                fi
                                echo "::group::Building $po_lang translation as of $POT_CREATION_DATE"
                                rm -r docs/
                                git restore --source "$(git rev-list -n 1 --before "$POT_CREATION_DATE" @)" docs/
                                # Set language and adjust site URL. Clear the redirects
                                # since they are in sync with the source files, not the
                                # translation.
                                MDBOOK_BOOK__LANGUAGE=$po_lang \
                                MDBOOK_OUTPUT__HTML__SITE_URL=/%(target)s/$po_lang/ \
                                MDBOOK_OUTPUT__HTML__REDIRECT='{}' \
                                devenv shell mdbook build -d book/$po_lang
                                mv book/$po_lang/html book/html/$po_lang
                                echo "::endgroup::"
                            done
                        ||| % {target: target},
                    },
                    {
                        name: "Setup Pages",
                        uses: "actions/configure-pages@v6",
                    },
                    {
                        name: "Upload artifact",
                        uses: "actions/upload-pages-artifact@v5",
                        with: {
                            path: "./book/html",
                        },
                    },
                    {
                        name: "Deploy to GitHub Pages",
                        uses: "actions/deploy-pages@v5",
                        "if": "github.event_name != 'pull_request'",
                    },
                ],
            },
        }
    },
    quote_keys=false,
)
