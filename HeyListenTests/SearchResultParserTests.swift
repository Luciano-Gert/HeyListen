import Testing
import Foundation
@testable import HeyListen

struct SearchResultParserTests {
    @Test func testParseValidHTMLWithInitialData() {
        let fixtureJSON = """
        {
          "contents": {
            "twoColumnSearchResultsRenderer": {
              "primaryContents": {
                "sectionListRenderer": {
                  "contents": [
                    {
                      "itemSectionRenderer": {
                        "contents": [
                          {
                            "videoRenderer": {
                              "videoId": "testVid12345",
                              "title": { "runs": [{ "text": "Swift 6 Concurrency Tutorial" }] },
                              "ownerText": { "runs": [{ "text": "Apple Developer Channel" }] },
                              "lengthText": { "simpleText": "12:34" },
                              "thumbnail": {
                                "thumbnails": [
                                  { "url": "https://i.ytimg.com/vi/testVid12345/hqdefault.jpg", "width": 480, "height": 360 }
                                ]
                              }
                            }
                          },
                          {
                            "channelRenderer": {
                              "channelId": "UC1234567890"
                            }
                          }
                        ]
                      }
                    }
                  ]
                }
              }
            }
          }
        }
        """

        let html = "<html><head><script>var ytInitialData = \(fixtureJSON);</script></head><body></body></html>"
        let results = SearchResultParser.parse(html: html)

        #expect(results.count == 1)
        #expect(results[0].videoId == "testVid12345")
        #expect(results[0].title == "Swift 6 Concurrency Tutorial")
        #expect(results[0].channelTitle == "Apple Developer Channel")
        #expect(results[0].durationText == "12:34")
        #expect(results[0].thumbnailURL?.absoluteString == "https://i.ytimg.com/vi/testVid12345/hqdefault.jpg")
    }

    @Test func testResilienceToMissingFields() {
        let minimalJSON = """
        {
          "contents": {
            "twoColumnSearchResultsRenderer": {
              "primaryContents": {
                "sectionListRenderer": {
                  "contents": [
                    {
                      "itemSectionRenderer": {
                        "contents": [
                          {
                            "videoRenderer": {
                              "videoId": "minimalVid11"
                            }
                          }
                        ]
                      }
                    }
                  ]
                }
              }
            }
          }
        }
        """

        let results = SearchResultParser.parseJSONData(minimalJSON.data(using: .utf8)!)
        #expect(results.count == 1)
        #expect(results[0].videoId == "minimalVid11")
        #expect(results[0].title.isEmpty)
        #expect(results[0].channelTitle.isEmpty)
        #expect(results[0].durationText.isEmpty)
        #expect(results[0].thumbnailURL == nil)
    }

    @Test func testInvalidHTMLReturnsEmpty() {
        let invalidHTML = "<html><head></head><body>No data here</body></html>"
        let results = SearchResultParser.parse(html: invalidHTML)
        #expect(results.isEmpty)
    }
}
