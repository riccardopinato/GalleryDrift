import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/search/combined_search.dart';

void main() {
  const docs = [
    PhotoSearchDocument(id:'1', filename:'IMG_0123.jpg', album:'Compleanno',
      labels:['Cat','Pet','Mammal']),
    PhotoSearchDocument(id:'2', filename:'fullmoon.jpg', album:'Estate',
      labels:['Moon','Night']),
    PhotoSearchDocument(id:'3', filename:'IMG_2244.jpg', album:'Parigi 2026',
      labels:['City','Building']),
    PhotoSearchDocument(id:'4', filename:'IMG_0004.jpg', album:'Camper in Toscana',
      labels:['Caravan','Camping']),
    PhotoSearchDocument(id:'5', filename:'My Cat Luna.jpg', album:'Animali',
      labels:[]),
    PhotoSearchDocument(id:'6', filename:'IMG_0019.jpg', album:'New York 2024',
      labels:['Skyscraper']),
  ];

  test('cat, moon and camper can be found from labels and filenames', () {
    expect(PhotoSearch.find('gatto',docs).map((x)=>x.document.id),['1']);
    expect(PhotoSearch.find('luna',docs).map((x)=>x.document.id),['5','2']);
    expect(PhotoSearch.find('camper',docs).map((x)=>x.document.id),['4']);
  });
  test('folders and multiword place names are always searchable', () {
    expect(PhotoSearch.find('Parigi',docs).single.document.id,'3');
    expect(PhotoSearch.find('new york',docs).single.document.id,'6');
    expect(PhotoSearch.find('Compleanno',docs).single.document.id,'1');
  });
  test('no false match for unknown city in visual labels', () {
    expect(PhotoSearch.find('Tokyo',docs),isEmpty);
  });
  test('query requires all words, stays accent-insensitive', () {
    expect(PhotoSearch.find('gatto compleanno',docs).single.document.id,'1');
    expect(PhotoSearch.normalize('Città  PARIGI'),'citta parigi');
    expect(PhotoSearch.find('',docs),isEmpty);
  });

  test('combining accents preserve metadata words and label aliases', () {
    const accented = [
      PhotoSearchDocument(
        id: 'a', filename: 'Sa\u0303o Paulo.jpg', album: 'Reunion',
      ),
      PhotoSearchDocument(
        id: 'b', filename: 'IMG_0001.jpg', album: 'Montan\u0303a azul',
      ),
      PhotoSearchDocument(
        id: 'c', filename: 'IMG_0002.jpg', album: 'Other',
        labels: ['Mountain'],
      ),
      PhotoSearchDocument(
        id: 'd', filename: 'IMG_0003.jpg', album: 'Re\u0301union',
      ),
    ];
    expect(PhotoSearch.normalize('Sa\u0303o Paulo'), 'sao paulo');
    expect(PhotoSearch.normalize('montan\u0303a'), 'montana');
    expect(PhotoSearch.find('São Paulo', accented).single.document.id, 'a');
    expect(PhotoSearch.find('Sa\u0303o Paulo', accented).single.document.id, 'a');
    expect(PhotoSearch.find('montaña', accented).map((x) => x.document.id),
        ['b', 'c']);
    expect(PhotoSearch.find('montan\u0303a', accented).map((x) => x.document.id),
        ['b', 'c']);
    expect(PhotoSearch.find('Réunion', accented).map((x) => x.document.id),
        ['a', 'd']);
    expect(PhotoSearch.normalize('São-Paulo / 2026'), 'sao paulo 2026');
    expect(PhotoSearch.find('montan\u0303a missing', accented), isEmpty);
  });
}
