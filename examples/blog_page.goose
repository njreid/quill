// Complete standalone example: rendering a full HTML5 page with Goose ADTs,
// safe URLs, and automatic XSS escaping into a single zero-allocation `u8[>..]` buffer.
//
// Run from the repo root:
//   goose run examples/blog_page.goose

import quill from "..";

enum PostStatus {
    Draft,
    Published { views: u64 },
    Archived { reason: u8[varint] },
}

struct Article {
    id: i64,
    title: u8[varint],
    url: u8[varint],
    summary: u8[varint],
    status: PostStatus..,
}

fn render_badge(h: quill::Html&, status: const PostStatus..&) {
    match status {
        Draft => {
            h.span() {
                h.class_attr("badge badge-draft");
                h.text("Draft");
            };
        },
        Published p => {
            h.span() {
                h.class_attr("badge badge-live");
                h.text("Published (");
                h.text_u64(p.views);
                h.text(" views)");
            };
        },
        Archived a => {
            h.span() {
                h.class_attr("badge badge-archived");
                h.text("Archived: ");
                h.text(a.reason[..]);
            };
        },
    }
}

fn render_page(out: u8[>..]&, site_title: const u8[:], articles: const Article[>..]&) {
    quill::document(out) { h =>
        h.html() {
            h.attr("lang", "en");
            h.head() {
                h.meta() { h.attr("charset", "utf-8"); };
                h.elem("title") { h.text(site_title); };
                h.link() {
                    h.attr("rel", "stylesheet");
                    h.href_safe("/static/app.css");
                };
            };
            h.body() {
                h.header() {
                    h.h1() { h.text(site_title); };
                    h.nav() {
                        h.a() { h.href_safe("/"); h.text("Home"); };
                        h.a() { h.href_safe("/rss.xml"); h.text("RSS"); };
                    };
                };
                // Note: Goose drops imported `fn main`, so HTML <main> is `main_el` (or `h.elem("main")`).
                h.main_el() {
                    h.id_attr("content");
                    h.ul() {
                        for a in articles {
                            h.li() {
                                h.attr_i64("data-article-id", a.id);
                                h.h2() {
                                    h.a() {
                                        // Blocks javascript:/data:/vbscript: URLs automatically (falls back to "#")
                                        h.href_safe(a.url[..]);
                                        h.text(a.title[..]);
                                    };
                                };
                                render_badge(h, a.status);
                                h.p() { h.text(a.summary[..]); };
                            };
                        }
                    };
                };
            };
        };
    };
}

fn main() {
    var articles: Article[>..] = [];
    articles.push(Article {
        id: 1,
        title: "Zero-Allocation HTML in Goose",
        url: "/posts/zero-alloc-html",
        summary: "Trailing blocks & compile-time function values make streaming SSR fast & safe.",
        status: PostStatus.Published { views: 1420 },
    });
    articles.push(Article {
        id: 2,
        title: "Escaping <script> & \"Quotes\" Automatically",
        url: "javascript:alert('blocked')",
        summary: "Untrusted text and hostile URLs are neutralized by construction.",
        status: PostStatus.Archived { reason: "Replaced by v2 <guide>" },
    });
    articles.push(Article {
        id: 3,
        title: "Upcoming Post",
        url: "https://example.com/draft",
        summary: "Work in progress.",
        status: PostStatus.Draft,
    });

    var buf: u8[>..] = [];
    render_page(buf, "Quill Engineering Blog", articles);
    print(buf);
}
