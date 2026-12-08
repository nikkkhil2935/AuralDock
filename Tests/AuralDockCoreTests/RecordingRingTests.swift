import AudioDSP
import Testing

struct RecordingRingTests {
    @Test func explicitStartStopAndFIFO() throws {
        let ring = try #require(ad_record_create(4))
        defer { ad_record_destroy(ring) }
        let input: [Float] = [1,2,3,4,5,6,7,8]
        var output = [Float](repeating: 0, count: 8)
        #expect(ad_record_write(ring, input, 4) == 0)
        #expect(ad_record_start(ring))
        #expect(!ad_record_start(ring))
        #expect(ad_record_write(ring, input, 4) == 4)
        #expect(ad_record_read(ring, &output, 2) == 2)
        #expect(Array(output.prefix(4)) == [1,2,3,4])
        #expect(ad_record_write(ring, input, 4) == 2)
        #expect(ad_record_dropped(ring) == 2)
        ad_record_stop(ring)
        #expect(ad_record_quiescent(ring))
        #expect(ad_record_write(ring, input, 4) == 0)
        #expect(ad_record_read(ring, &output, 4) == 4)
        #expect(output == [5,6,7,8,1,2,3,4])
        #expect(ad_record_read(ring, &output, 4) == 0)
        #expect(ad_record_start(ring))
        #expect(ad_record_dropped(ring) == 0)
        #expect(ad_record_read(ring, &output, 4) == 0)
        ad_record_stop(ring)
    }
    @Test func invalidCapacityRejected() {
        #expect(ad_record_create(0) == nil)
        #expect(ad_record_create(262145) == nil)
    }
}
