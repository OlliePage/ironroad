import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools/roadmap'))
import build_privacy_page as builder  # noqa: E402


class PrivacyPage(unittest.TestCase):
    def setUp(self):
        self.text = (ROOT / builder.POLICY).read_text(encoding='utf-8')
        self.page = builder.page(self.text)

    def test_the_whole_policy_is_on_it_and_none_of_the_notes(self):
        policy, _, notes = self.text.partition(builder.NOTES)
        plain = re.sub(r'\s+', ' ', re.sub(r'<[^>]+>', '', self.page.split('<main>')[1]))
        for heading in re.findall(r'^## (.+)$', policy, re.M):
            self.assertIn(heading, plain)
        for heading in re.findall(r'^\*\*(.+?)\*\*', notes, re.M):
            self.assertNotIn(heading, plain)
        self.assertNotIn('Draft', self.page)
        self.assertNotRegex(plain, r'\*\*|\]\(|^#')

    def test_the_app_links_to_this_page(self):
        address = re.search(r'IronroadPrivacyPolicy: "([^"]*)"', (ROOT / 'app/project.yml').read_text())[1]
        graph = (ROOT / 'docs/roadmap/tech-tree.json').read_text()
        pages = re.search(r'"pagesUrl": "([^"]+)"', graph)[1]
        self.assertEqual(address, pages + builder.PAGE)

    def test_a_policy_without_its_end_is_not_published(self):
        with self.assertRaises(SystemExit):
            builder.page(self.text.partition(builder.NOTES)[0])

    def test_a_link_out_of_the_repository_is_not_published(self):
        with self.assertRaises(SystemExit):
            builder.page(self.text.replace('## Age', '[here](../other.md)\n\n## Age'))


if __name__ == '__main__':
    unittest.main()
