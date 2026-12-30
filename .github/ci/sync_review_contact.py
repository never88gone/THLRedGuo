#!/usr/bin/env python3
import argparse
import json
import socket
import sys
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode

from set_testflight_notes import BASE, api_request, get_credentials, make_jwt, request_with_retry

DEFAULT_BUNDLE_IDS = (
    'com.never88gone.redlook',
    'com.never88gone.thlredhaw',
)
DEFAULT_CONTACT_FIRST_NAME = 'never88'
DEFAULT_CONTACT_LAST_NAME = 'gone'
DEFAULT_CONTACT_PHONE = '+372 5701 0027'
DEFAULT_CONTACT_EMAIL = 'support@thltv.com'

EDITABLE_APP_STORE_STATES = frozenset({
    'PREPARE_FOR_SUBMISSION',
    'DEVELOPER_REJECTED',
    'REJECTED',
    'METADATA_REJECTED',
    'INVALID_BINARY',
    'WAITING_FOR_REVIEW',
    'IN_REVIEW',
})


def build_contact_attributes(existing, first_name, last_name, phone, default_email):
    existing = existing or {}
    email = existing.get('contactEmail') or default_email
    desired = {
        'contactFirstName': first_name,
        'contactLastName': last_name,
        'contactPhone': phone,
    }
    if email and not existing.get('contactEmail'):
        desired['contactEmail'] = email

    changed = any(existing.get(key) != value for key, value in desired.items())
    return desired, changed


def sync_beta_review_detail(
    request,
    app_id,
    first_name=DEFAULT_CONTACT_FIRST_NAME,
    last_name=DEFAULT_CONTACT_LAST_NAME,
    phone=DEFAULT_CONTACT_PHONE,
    default_email=DEFAULT_CONTACT_EMAIL,
    dry_run=False,
):
    response = request(f'/apps/{app_id}/betaAppReviewDetail')
    detail = response.get('data') or {}
    existing = detail.get('attributes') or {}
    attributes, changed = build_contact_attributes(existing, first_name, last_name, phone, default_email)
    if not detail.get('id'):
        return {'status': 'missing', 'attributes': existing}
    if not changed:
        return {'status': 'unchanged', 'id': detail['id'], 'attributes': existing}
    if dry_run:
        return {'status': 'would_update', 'id': detail['id'], 'attributes': attributes}

    updated = request(
        f"/betaAppReviewDetails/{detail['id']}",
        'PATCH',
        {
            'data': {
                'type': 'betaAppReviewDetails',
                'id': detail['id'],
                'attributes': attributes,
            }
        },
    )
    return {
        'status': 'updated',
        'id': detail['id'],
        'attributes': (updated.get('data') or {}).get('attributes') or attributes,
    }


def sync_app_store_review_details(
    request,
    app_id,
    first_name=DEFAULT_CONTACT_FIRST_NAME,
    last_name=DEFAULT_CONTACT_LAST_NAME,
    phone=DEFAULT_CONTACT_PHONE,
    default_email=DEFAULT_CONTACT_EMAIL,
    dry_run=False,
):
    versions = request(f'/apps/{app_id}/appStoreVersions?limit=50').get('data') or []
    results = []
    for version in versions:
        version_id = version['id']
        v_attrs = version.get('attributes') or {}
        platform = v_attrs.get('platform')
        version_string = v_attrs.get('versionString')
        app_store_state = v_attrs.get('appStoreState')
        if app_store_state not in EDITABLE_APP_STORE_STATES:
            results.append({
                'versionId': version_id,
                'platform': platform,
                'versionString': version_string,
                'appStoreState': app_store_state,
                'status': 'skipped_state',
            })
            continue

        detail = None
        try:
            detail_resp = request(f'/appStoreVersions/{version_id}/appStoreReviewDetail')
            detail = detail_resp.get('data')
        except HTTPError as error:
            if error.code != 404:
                raise

        if detail and detail.get('id'):
            existing = detail.get('attributes') or {}
            attributes, changed = build_contact_attributes(
                existing, first_name, last_name, phone, default_email
            )
            if not changed:
                results.append({
                    'versionId': version_id,
                    'platform': platform,
                    'versionString': version_string,
                    'appStoreState': app_store_state,
                    'status': 'unchanged',
                    'id': detail['id'],
                    'attributes': existing,
                })
                continue
            if dry_run:
                results.append({
                    'versionId': version_id,
                    'platform': platform,
                    'versionString': version_string,
                    'appStoreState': app_store_state,
                    'status': 'would_update',
                    'id': detail['id'],
                    'attributes': attributes,
                })
                continue
            updated = request(
                f"/appStoreReviewDetails/{detail['id']}",
                'PATCH',
                {
                    'data': {
                        'type': 'appStoreReviewDetails',
                        'id': detail['id'],
                        'attributes': attributes,
                    }
                },
            )
            results.append({
                'versionId': version_id,
                'platform': platform,
                'versionString': version_string,
                'appStoreState': app_store_state,
                'status': 'updated',
                'id': detail['id'],
                'attributes': (updated.get('data') or {}).get('attributes') or attributes,
            })
            continue

        create_attributes = {
            'contactFirstName': first_name,
            'contactLastName': last_name,
            'contactPhone': phone,
            'contactEmail': default_email,
        }
        if dry_run:
            results.append({
                'versionId': version_id,
                'platform': platform,
                'versionString': version_string,
                'appStoreState': app_store_state,
                'status': 'would_create',
                'attributes': create_attributes,
            })
            continue
        created = request(
            '/appStoreReviewDetails',
            'POST',
            {
                'data': {
                    'type': 'appStoreReviewDetails',
                    'attributes': create_attributes,
                    'relationships': {
                        'appStoreVersion': {
                            'data': {
                                'type': 'appStoreVersions',
                                'id': version_id,
                            }
                        }
                    },
                }
            },
        )
        created_data = created.get('data') or {}
        results.append({
            'versionId': version_id,
            'platform': platform,
            'versionString': version_string,
            'appStoreState': app_store_state,
            'status': 'created',
            'id': created_data.get('id'),
            'attributes': created_data.get('attributes') or create_attributes,
        })
    return results


def sync_review_contact_for_app(
    request,
    app_id,
    first_name=DEFAULT_CONTACT_FIRST_NAME,
    last_name=DEFAULT_CONTACT_LAST_NAME,
    phone=DEFAULT_CONTACT_PHONE,
    default_email=DEFAULT_CONTACT_EMAIL,
    include_app_store=True,
    dry_run=False,
):
    report = {
        'appId': app_id,
        'betaAppReviewDetail': sync_beta_review_detail(
            request,
            app_id,
            first_name=first_name,
            last_name=last_name,
            phone=phone,
            default_email=default_email,
            dry_run=dry_run,
        ),
    }
    if include_app_store:
        report['appStoreReviewDetails'] = sync_app_store_review_details(
            request,
            app_id,
            first_name=first_name,
            last_name=last_name,
            phone=phone,
            default_email=default_email,
            dry_run=dry_run,
        )
    return report


def create_asc_request(key_id, issuer_id, private_key):
    socket.setdefaulttimeout(40)

    def operation(path, method, body):
        return api_request(BASE + path, make_jwt(key_id, issuer_id, private_key), method=method, data=body)

    def request(path, method='GET', body=None):
        return request_with_retry(operation, path, method, body)

    return request


def main():
    parser = argparse.ArgumentParser(description='同步 App Store Connect 审核联系人与电话')
    parser.add_argument('--bundle-id', action='append', dest='bundle_ids')
    parser.add_argument('--first-name', default=DEFAULT_CONTACT_FIRST_NAME)
    parser.add_argument('--last-name', default=DEFAULT_CONTACT_LAST_NAME)
    parser.add_argument('--phone', default=DEFAULT_CONTACT_PHONE)
    parser.add_argument('--email', default=DEFAULT_CONTACT_EMAIL)
    parser.add_argument('--beta-only', action='store_true')
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()

    key_id, issuer_id, private_key = get_credentials()
    if not all([key_id, issuer_id, private_key]):
        raise SystemExit('App Store Connect credentials are missing')

    request = create_asc_request(key_id, issuer_id, private_key)
    bundle_ids = args.bundle_ids or list(DEFAULT_BUNDLE_IDS)
    results = []
    for bundle_id in bundle_ids:
        apps = request('/apps?' + urlencode({'filter[bundleId]': bundle_id})).get('data') or []
        if len(apps) != 1:
            raise SystemExit(f'Expected exactly one matching app for {bundle_id}')
        app = apps[0]
        report = sync_review_contact_for_app(
            request,
            app['id'],
            first_name=args.first_name,
            last_name=args.last_name,
            phone=args.phone,
            default_email=args.email,
            include_app_store=not args.beta_only,
            dry_run=args.dry_run,
        )
        report['bundleId'] = bundle_id
        report['name'] = (app.get('attributes') or {}).get('name')
        results.append(report)

    print(json.dumps(results, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
