import http.client
import json
import threading
import unittest
from unittest.mock import patch

import app


class CourseWebsiteTests(unittest.TestCase):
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
        self.config = patch.dict(app.CFG, name='web-01', label='web-01', group='', color='#c0392b')
        self.metadata = patch.dict(app.META, region='eastus', zone='1', privateIp='10.70.2.4', vmSize='Standard_B1s')
        self.config.start()
        self.metadata.start()
        self.addCleanup(self.config.stop)
        self.addCleanup(self.metadata.stop)

    def request(self, path):
        connection = http.client.HTTPConnection('127.0.0.1', self.server.server_port, timeout=5)
        self.addCleanup(connection.close)
        connection.request('GET', path)
        response = connection.getresponse()
        return response.status, dict(response.getheaders()), response.read().decode('utf-8')

    def test_backend_pages_use_course_branding_and_distinct_identities(self):
        for number, color in ((1, '#c0392b'), (2, '#1e8449'), (3, '#1f618d')):
            with self.subTest(backend=number):
                name = 'web-%02d' % number
                with patch.dict(app.CFG, name=name, label=name, color=color):
                    status, headers, body = self.request('/')
                self.assertEqual(status, 200)
                self.assertIn('<title>%s | KodeKloud AZ-104</title>' % name, body)
                self.assertIn('KodeKloud &middot; AZ-104 &middot; Azure Load Balancer', body)
                self.assertIn('<h1>%s</h1>' % name, body)
                self.assertIn(color, body)
                self.assertNotIn('Load Balancers in Azure &middot; demo site', body)
                self.assertNotIn('Infra2AI', body)
                self.assertNotIn('myprofile.trafficmanager.net', body)
                self.assertEqual(headers['X-Served-By'], name)
                self.assertEqual(headers['Connection'], 'close')

    def test_live_view_is_course_branded(self):
        status, _, body = self.request('/watch')
        self.assertEqual(status, 200)
        self.assertIn('<title>Load Balancer Live View | KodeKloud AZ-104</title>', body)
        self.assertIn('KodeKloud &middot; AZ-104 &middot; Azure Load Balancer', body)
        self.assertIn('Who answered', body)
        self.assertNotIn('Infra2AI', body)

    def test_health_probe_and_backend_facts_remain_usable(self):
        status, _, body = self.request('/healthz')
        self.assertEqual((status, body), (200, 'ok\n'))
        status, _, body = self.request('/api/whoami')
        self.assertEqual(status, 200)
        facts = json.loads(body)
        self.assertEqual(facts['server'], 'web-01')
        self.assertEqual(facts['privateIp'], '10.70.2.4')
        self.assertEqual(facts['zone'], '1')
        self.assertEqual(facts['region'], 'eastus')

    def test_error_page_is_course_branded(self):
        status, _, body = self.request('/missing')
        self.assertEqual(status, 404)
        self.assertIn('<title>404 | KodeKloud AZ-104</title>', body)
        self.assertIn('KodeKloud &middot; AZ-104 &middot; Azure Load Balancer', body)
        self.assertNotIn('Infra2AI', body)


if __name__ == '__main__':
    unittest.main()
