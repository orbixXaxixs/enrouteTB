import importlib.util
import pathlib
import tempfile
import unittest
from collections import Counter
import xml.etree.ElementTree as ET
P=pathlib.Path(__file__).resolve().parent.parent/'tools'/'build_obstacle_catalog.py'
spec=importlib.util.spec_from_file_location('obstacle_catalog',P)
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)

class ObstacleTests(unittest.TestCase):
    def test_strict_heights(self):
        for v in ('approx 50','50;70','3 floors','-1','NaN','1234','50-60',None):self.assertIsNone(m.metres(v))
        self.assertAlmostEqual(m.metres('100 ft'),30.48)
        self.assertEqual(m.metres('50,5 m'),50.5)
        self.assertIsNone(m.osm_height({'height':'150'},'Windrad'))
        self.assertEqual(m.osm_height({'height:hub':'120','rotor:diameter':'100'},'Windrad'),170)
    def test_classes(self):
        self.assertEqual(m.osm_type({'power':'tower'}),'Strommast')
        self.assertEqual(m.osm_type({'man_made':'chimney','building':'yes'}),'Schornstein')
        self.assertEqual(m.osm_type({'building':'tower'}),'Turm')
        self.assertEqual(m.LIMITS,{'Windrad':0,'Funkmast':50,'Schornstein':50,'Turm':50,'Gebäude':100,'Strommast':60})
    def test_mastr_status_and_missing_height(self):
        root=ET.Element('rows')
        for id,status,hub,rotor in [('SEE1','35','100','80'),('SEE2','37','100',''),('SEE3','31','100','80'),('SEE4','38','100','80')]:
            e=ET.SubElement(root,'EinheitWind')
            for k,v in dict(EinheitMastrNummer=id,EinheitBetriebsstatus=status,Breitengrad='51',Laengengrad='7',Nabenhoehe=hub,Rotordurchmesser=rotor).items():ET.SubElement(e,k).text=v
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/'wind.xml';ET.ElementTree(root).write(p)
            a=list(m.read_mastr(p,Counter()))
        self.assertEqual(len(a),2);self.assertEqual(a[0]['height_agl_m'],140);self.assertIsNone(a[1]['height_agl_m'])
    def test_dedup_nearby_not_distinct(self):
        a=m.record('SEE1','Windrad',51,7,130,'MaStR')
        b=m.record('n1','Windrad',51.00002,7,150,'OSM')
        c=m.record('SEE2','Windrad',51.001,7,160,'MaStR')
        out=m.dedup([a,b,c],Counter())
        self.assertEqual(len(out),2);self.assertEqual(out[0]['height_agl_m'],150)
        self.assertEqual(out[0]['height_source'],'OSM')
    def test_raster_missing_or_near_edge_not_accepted(self):
        try:
            import numpy as np, rasterio
            from rasterio.transform import from_origin
        except ImportError:self.skipTest('rasterio not installed')
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/'a.tif'
            with rasterio.open(p,'w',driver='GTiff',width=5,height=5,count=1,dtype='float32',crs='EPSG:4326',transform=from_origin(7,51.0005,.0001,.0001),nodata=-9999) as f:
                a=np.full((5,5),100,dtype='float32');a[1,2]=120;f.write(a,1)
            t=m.Terrain([p])
            self.assertEqual(t.elevation(51.00025,7.00025)[0],120)
            self.assertEqual(t.elevation(52,7),(None,None));t.close()
if __name__=='__main__':unittest.main()
