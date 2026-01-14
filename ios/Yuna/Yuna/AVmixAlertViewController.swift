import UIKit

class AVmixAlertViewController: UIViewController {
    
    private let alertTitle: String
    private let message: String
    private let showCancel: Bool
    private let okColor: UIColor
    private let cancelColor: UIColor
    private let completion: (Bool) -> Void
    
    private let containerView = UIView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let stackView = UIStackView()
    
    init(title: String,
         message: String,
         showCancel: Bool = true,
         okColor: UIColor,
         cancelColor: UIColor,
         completion: @escaping (Bool) -> Void) {
        
        self.alertTitle = title
        self.message = message
        self.showCancel = showCancel
        self.okColor = okColor
        self.cancelColor = cancelColor
        self.completion = completion
        
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
    }
    
    private func setupUI() {
        view.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        
        // Container
        containerView.backgroundColor =  UIColor.init(red: 45.0/255.0, green: 49.0/255.0, blue: 59.0/255.0, alpha: 1.0)
        containerView.layer.cornerRadius = 28
        containerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(containerView)
        
        NSLayoutConstraint.activate([
            containerView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            containerView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            containerView.widthAnchor.constraint(equalToConstant: 280)
        ])
        
        // Title
        titleLabel.text = alertTitle
        titleLabel.font = UIFont.boldSystemFont(ofSize: 18)
        titleLabel.textAlignment = .center
        titleLabel.textColor = .white
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        
        // Message
        messageLabel.text = message
        messageLabel.font = UIFont.systemFont(ofSize: 15)
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.textColor = UIColor.init(red: 210.0/255.0, green: 210.0/255.0, blue: 210.0/255.0, alpha: 1.0)
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        
        // Buttons
        stackView.axis = .horizontal
        stackView.distribution = .fillEqually
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.spacing = 8
     
        
        if showCancel {
            let cancelButton = UIButton(type: .system)
            cancelButton.setTitle("Cancel", for: .normal)
            cancelButton.backgroundColor = UIColor.init(red: 26.0/255.0, green: 28.0/255.0, blue: 36.0/255.0, alpha: 1.0)
            cancelButton.setTitleColor(cancelColor, for: .normal)
            cancelButton.titleLabel?.font = UIFont.systemFont(ofSize: 17)
            cancelButton.layer.cornerRadius = 16
            cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
            stackView.addArrangedSubview(cancelButton)
        }
        
        let okButton = UIButton(type: .system)
        okButton.setTitle("OK", for: .normal)
        okButton.backgroundColor = UIColor.init(red: 26.0/255.0, green: 28.0/255.0, blue: 36.0/255.0, alpha: 1.0)
        okButton.setTitleColor(okColor, for: .normal)
        okButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 17)
        okButton.layer.cornerRadius = 16
        okButton.addTarget(self, action: #selector(okTapped), for: .touchUpInside)
        
        stackView.addArrangedSubview(okButton)
        
        // Layout stack
        let contentStack = UIStackView(arrangedSubviews: [titleLabel, messageLabel, stackView])
        contentStack.axis = .vertical
        contentStack.spacing = 16
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(contentStack)
        
        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 20),
            contentStack.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -16),
            contentStack.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -16),
            stackView.heightAnchor.constraint(equalToConstant: 44)
        ])
    }
    
    @objc private func okTapped() {
        dismiss(animated: true) {
            self.completion(true)
        }
    }
    
    @objc private func cancelTapped() {
        dismiss(animated: true) {
            self.completion(false)
        }
    }
}
