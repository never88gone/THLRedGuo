import Foundation

final class HongguoBusinessRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let manualRedirect = task.originalRequest.flatMap {
            URLProtocol.property(forKey: "THLManualRedirect", in: $0) as? Bool
        } == true
        if manualRedirect || task.originalRequest?.value(forHTTPHeaderField: "Cookie") != nil {
            completionHandler(nil)
        } else {
            completionHandler(request)
        }
    }
}
