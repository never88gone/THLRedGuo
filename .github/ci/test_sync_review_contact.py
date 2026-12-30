import io
import sys
import unittest
from pathlib import Path
from urllib.error import HTTPError

CI_DIR = Path(__file__).resolve().parent
if str(CI_DIR) not in sys.path:
    sys.path.insert(0, str(CI_DIR))

import sync_review_contact as src  # noqa: E402


class SyncReviewContactTests(unittest.TestCase):
    def test_build_contact_attributes_preserves_existing_email_and_detects_no_change(self):
        attrs, changed = src.build_contact_attributes(
            {
                'contactFirstName': 'never88',
                'contactLastName': 'gone',
                'contactPhone': '+372 5701 0027',
                'contactEmail': 'custom@thltv.com',
            },
            'never88',
            'gone',
            '+372 5701 0027',
            'support@thltv.com',
        )
        self.assertFalse(changed)
        self.assertNotIn('contactEmail', attrs)

        attrs_missing_email, changed_missing = src.build_contact_attributes(
            {},
            'never88',
            'gone',
            '+372 5701 0027',
            'support@thltv.com',
        )
        self.assertTrue(changed_missing)
        self.assertEqual(attrs_missing_email['contactEmail'], 'support@thltv.com')

    def test_sync_review_contact_for_app_updates_beta_and_app_store_versions(self):
        calls = []

        def fake_request(path, method='GET', body=None):
            calls.append((method, path, body))
            if method == 'GET' and path == '/apps/6847071513/betaAppReviewDetail':
                return {
                    'data': {
                        'id': '6847071513',
                        'attributes': {
                            'contactFirstName': 'gone',
                            'contactLastName': 'never',
                            'contactPhone': '+8618995584731',
                            'contactEmail': 'support@thltv.com',
                        },
                    }
                }
            if method == 'PATCH' and path == '/betaAppReviewDetails/6847071513':
                return {'data': {'id': '6847071513', 'attributes': body['data']['attributes']}}
            if method == 'GET' and path == '/apps/6847071513/appStoreVersions?limit=50':
                return {
                    'data': [
                        {
                            'id': 'v-prepare',
                            'attributes': {
                                'platform': 'TV_OS',
                                'versionString': '1.0',
                                'appStoreState': 'PREPARE_FOR_SUBMISSION',
                            },
                        },
                        {
                            'id': 'v-waiting',
                            'attributes': {
                                'platform': 'TV_OS',
                                'versionString': '1.0.0',
                                'appStoreState': 'WAITING_FOR_REVIEW',
                            },
                        },
                        {
                            'id': 'v-live',
                            'attributes': {
                                'platform': 'IOS',
                                'versionString': '0.9.0',
                                'appStoreState': 'READY_FOR_SALE',
                            },
                        },
                    ]
                }
            if method == 'GET' and path == '/appStoreVersions/v-prepare/appStoreReviewDetail':
                raise HTTPError(path, 404, 'Not Found', {}, io.BytesIO(b''))
            if method == 'POST' and path == '/appStoreReviewDetails':
                return {
                    'data': {
                        'id': 'created-detail',
                        'attributes': body['data']['attributes'],
                    }
                }
            if method == 'GET' and path == '/appStoreVersions/v-waiting/appStoreReviewDetail':
                return {
                    'data': {
                        'id': 'rev-1',
                        'attributes': {
                            'contactFirstName': '享风',
                            'contactLastName': '赵',
                            'contactPhone': '+86 18995584731',
                            'contactEmail': 'support@thltv.com',
                        },
                    }
                }
            if method == 'PATCH' and path == '/appStoreReviewDetails/rev-1':
                return {'data': {'id': 'rev-1', 'attributes': body['data']['attributes']}}
            raise AssertionError(f'Unexpected call: {method} {path}')

        report = src.sync_review_contact_for_app(fake_request, '6847071513')
        self.assertEqual(report['betaAppReviewDetail']['status'], 'updated')
        self.assertEqual(
            [item['status'] for item in report['appStoreReviewDetails']],
            ['created', 'updated', 'skipped_state'],
        )
        post_call = next(b for m, p, b in calls if m == 'POST' and p == '/appStoreReviewDetails')
        self.assertEqual(post_call['data']['attributes']['contactFirstName'], 'never88')
        self.assertEqual(post_call['data']['attributes']['contactLastName'], 'gone')
        self.assertEqual(post_call['data']['attributes']['contactPhone'], '+372 5701 0027')
        self.assertEqual(post_call['data']['attributes']['contactEmail'], 'support@thltv.com')

    def test_sync_review_contact_idempotent_when_already_matching(self):
        def fake_request(path, method='GET', body=None):
            if method != 'GET':
                raise AssertionError(f'Unexpected write call: {method} {path}')
            if path == '/apps/6818932198/betaAppReviewDetail':
                return {
                    'data': {
                        'id': '6818932198',
                        'attributes': {
                            'contactFirstName': 'never88',
                            'contactLastName': 'gone',
                            'contactPhone': '+372 5701 0027',
                            'contactEmail': 'support@thltv.com',
                        },
                    }
                }
            if path == '/apps/6818932198/appStoreVersions?limit=50':
                return {'data': []}
            raise AssertionError(f'Unexpected path: {path}')

        report = src.sync_review_contact_for_app(fake_request, '6818932198')
        self.assertEqual(report['betaAppReviewDetail']['status'], 'unchanged')


if __name__ == '__main__':
    unittest.main()
