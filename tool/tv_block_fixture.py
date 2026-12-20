# Copyright (c) 2026 ertcm
# SPDX-License-Identifier: LicenseRef-MITNC-1.0 (see ../LICENSE-MITNC)
"""Local-only integration fixture. Run with adb reverse tcp:18764 tcp:18764.

Set the TV server to http://127.0.0.1:18764 and restore the default after
the test. Do not retain identifiers or proxy any requests to a remote host.
"""
import json
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import urlparse, parse_qs

saved = {}
votes = 0

class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, data, status=200):
        payload = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        url = urlparse(self.path)
        query = parse_qs(url.query)
        if self.headers.get('Cookie') or self.headers.get('Authorization'):
            return self.reply('Unexpected account header', 400)
        if url.path == '/api/status/uptime':
            print('status ok', flush=True)
            return self.reply(1234)
        if url.path == '/api/userInfo' and query.get('userID'):
            print('stats ok', flush=True)
            return self.reply(dict(viewCount=12, minutesSaved=4.6, segmentCount=3))
        if url.path == '/api/skipSegments':
            key = query['videoID'][0], query['cid'][0]
            rows = [dict(cid=key[1], segment=[15, 26], category='sponsor', actionType='skip',
                         UUID='fixture-a', videoDuration=90),
                    dict(cid=key[1], segment=[38, 46], category='intro', actionType='skip',
                         UUID='fixture-b', videoDuration=90),
                    dict(cid='never-this-cid', segment=[1, 60], category='intro', UUID='other-page')]
            print('query ok', flush=True)
            return self.reply(rows + saved.get(key, []))
        self.reply('Not found', 404)

    def do_POST(self):
        global votes
        url = urlparse(self.path)
        query = parse_qs(url.query)
        if self.headers.get('Cookie') or self.headers.get('Authorization'):
            return self.reply('Unexpected account header', 400)
        if url.path == '/api/skipSegments':
            body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
            key = body['videoID'], str(body['cid'])
            segments = body['segments']
            if not body.get('userID') or not segments or not all(key):
                return self.reply('Missing field', 400)
            for s in segments:
                start, end = s['segment']
                if not 0 <= start <= end <= body['videoDuration'] or not s['category'] or not s['actionType']:
                    return self.reply('Invalid segment', 400)
            rows = saved.setdefault(key, [])
            ids = []
            for item in segments:
                uid = 'local-' + str(len(rows))
                ids.append({'UUID': uid})
                rows.append(dict(item, UUID=uid, videoDuration=body['videoDuration'], cid=key[1]))
            print('accepted', len(segments), 'segments', segments, flush=True)
            return self.reply(ids)
        if url.path == '/api/voteOnSponsorTime' and query.get('userID') and query.get('UUID'):
            if bool(query.get('category')) == bool(query.get('type')):
                return self.reply('Invalid vote', 400)
            votes += 1
            print('vote', votes, query.get('type') or query.get('category'), flush=True)
            return self.reply('OK')
        if url.path == '/api/viewedVideoSponsorTime':
            print('skip registered', flush=True)
            return self.reply('OK')
        self.reply('Not found', 404)

if __name__ == '__main__':
    HTTPServer(('127.0.0.1', 18764), Fixture).serve_forever()
