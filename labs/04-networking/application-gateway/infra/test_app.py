import http.client
import json
import threading
import unittest
from unittest.mock import patch

import app


class ApplicationGatewayWebsiteTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = app.DemoServer(('127.0.0.1', 0), app.Handler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def setUp(self):
        self.config = patch.dict(app.CFG, name='red-01', label='red-01', group='red',
                                 color='#b03a2e', hide_client=False)
        self.metadata = patch.dict(app.META, region='eastus', zone='1',
                                   privateIp='10.80.1.4', vmSize='Standard_B1s')
        self.config.start()
        self.metadata.start()
        self.addCleanup(self.config.stop)
        self.addCleanup(self.metadata.stop)

    def request(self, path, headers=None, method='GET'):
        connection = http.client.HTTPConnection('127.0.0.1', self.server.server_port, timeout=5)
        self.addCleanup(connection.close)
        connection.request(method, path, headers=headers or {})
        response = connection.getresponse()
        return response.status, dict(response.getheaders()), response.read().decode('utf-8')

    def test_six_backend_pages_use_course_branding_and_their_pool(self):
        for group, colors in (('red', ('#b03a2e', '#e74c3c')),
                              ('green', ('#1e8449', '#2ecc71')),
                              ('blue', ('#1f618d', '#3498db'))):
            for number, color in enumerate(colors, start=1):
                name = '%s-%02d' % (group, number)
                with self.subTest(backend=name), patch.dict(
                        app.CFG, name=name, label=name, group=group, color=color):
                    status, headers, body = self.request('/' + group + '/')
                    self.assertEqual(status, 200)
                    self.assertIn('KodeKloud &middot; AZ-104 &middot; Azure Application Gateway', body)
                    self.assertIn('<h1>%s</h1>' % name, body)
                    self.assertIn(group.capitalize() + ' pool', body)
                    self.assertIn(color, body)
                    self.assertNotIn('Azure Load Balancer', body)
                    self.assertNotIn('Infra2AI', body)
                    self.assertEqual(headers['X-Served-By'], name)
                    self.assertEqual(headers['X-Backend-Pool'], group)

    def test_pool_prefix_preserves_the_original_path_and_gateway_headers(self):
        path = '/red/api/whoami?demo=path'
        status, _, body = self.request(path, {
            'X-Forwarded-For': '198.51.100.8:45678',
            'X-Forwarded-Proto': 'https',
            'X-Course': 'KodeKloud-AZ104',
        })
        self.assertEqual(status, 200)
        facts = json.loads(body)
        self.assertEqual(facts['path'], path)
        self.assertEqual(facts['group'], 'red')
        self.assertEqual(facts['forwardedFor'], '198.51.100.8:45678')
        self.assertEqual(facts['forwardedProto'], 'https')
        self.assertEqual(facts['headers']['X-Course'], 'KodeKloud-AZ104')
        self.assertEqual(facts['scheme'], 'http')

    def test_wrong_pool_returns_a_branded_routing_error(self):
        status, _, body = self.request('/green/')
        self.assertEqual(status, 404)
        self.assertIn('KodeKloud AZ-104 Application Gateway', body)
        self.assertIn('red-01 in the red pool', body)
        self.assertIn('sent /green to the wrong pool', body)

    def test_live_view_and_links_stay_in_the_pool_even_without_a_trailing_slash(self):
        for path in ('/', '/red', '/red/'):
            with self.subTest(path=path):
                status, _, body = self.request(path)
                self.assertEqual(status, 200)
                self.assertIn('href="/red/watch"', body)
                self.assertIn('href="/red/api/whoami"', body)
        status, _, body = self.request('/red/watch')
        self.assertEqual(status, 200)
        self.assertIn('Application Gateway Live View | KodeKloud AZ-104', body)
        self.assertIn('const base="/red/"', body)
        self.assertIn('href="/red/"', body)
        self.assertNotIn('__BASE_', body)

    def test_recording_mode_hides_forwarded_client_addresses(self):
        with patch.dict(app.CFG, hide_client=True):
            status, _, body = self.request('/red/api/whoami', {
                'X-Forwarded-For': '198.51.100.8:45678',
                'X-Real-IP': '198.51.100.8',
            })
        self.assertEqual(status, 200)
        facts = json.loads(body)
        self.assertEqual(facts['forwardedFor'], 'hidden')
        self.assertEqual(facts['headers']['X-Forwarded-For'], 'hidden')
        self.assertEqual(facts['headers']['X-Real-IP'], 'hidden')
        self.assertNotIn('198.51.100.8', body)

    def test_health_probe_paths_work_without_counting_requests(self):
        before = app.SERVED['n']
        for path in ('/healthz', '/red/healthz'):
            status, _, body = self.request(path)
            self.assertEqual((status, body), (200, 'ok\n'))
        self.assertEqual(app.SERVED['n'], before)
        status, _, body = self.request('/red/healthz', method='HEAD')
        self.assertEqual((status, body), (200, ''))


if __name__ == '__main__':
    unittest.main()
